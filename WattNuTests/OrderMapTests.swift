import CoreLocation
import Foundation
import MapKit
import Testing
import UIKit
@testable import WattNu

@MainActor
struct OrderMapTests {
    @Test func eachPositionUsesItsOwnMarkerCoordinatesForDirections() throws {
        let playground = try OrderMapFixtures.job(1, latitude: 51.6101234, longitude: -7.5209874, level: "playground")
        let order = try OrderMapFixtures.commission(2, latitude: 51.610123, longitude: -7.520987)
        let other = try OrderMapFixtures.job(3, latitude: 51.62, longitude: 7.53)
        let content = OrderMapContent(commissions: [order], safetyInspections: [playground, other])
        #expect(content.locations.count == 2)
        let destinations = try content.locations.map { location in
            let directions = try #require(MapDirections(coordinate: location.coordinate))
            let components = try #require(URLComponents(url: directions.navigationURL, resolvingAgainstBaseURL: false))
            return try #require(components.queryItems?.first?.value)
        }
        #expect(destinations == ["51.610123,-7.520987", "51.62,7.53"])
    }

    @Test func sharedPositionsAndClustersCountJobsRatherThanLocations() throws {
        let jobs = [try OrderMapFixtures.job(1, overdue: true), try OrderMapFixtures.job(2), try OrderMapFixtures.job(3, latitude: 51.62)]
        let content = OrderMapContent(commissions: [try OrderMapFixtures.commission(4)], safetyInspections: jobs)
        #expect(content.locations.count == 2)
        #expect(content.counts.total == 4)
        let cluster = MKClusterAnnotation(memberAnnotations: content.locations.map { OrderMapLocationAnnotation(location: $0) })
        let coordinator = makeCoordinator()
        let map = ClusteredOrderMapView.makeMapView(coordinator: coordinator)
        let marker = try #require(coordinator.mapView(map, viewFor: cluster) as? OrderMapMarkerView)
        #expect(marker.glyphText == "4")
        #expect(marker.accessibilityLabel == "1 Auftrag · 3 Prüfungen")
        #expect(marker.markerTintColor == .systemRed)
        marker.configure(locations: OrderMapContent(commissions: [try OrderMapFixtures.commission(5)]).locations, isCluster: false)
        #expect(marker.clusteringIdentifier == "orders")
        #expect(marker.glyphText == nil)
        #expect(marker.glyphImage != nil)
        #expect(marker.markerTintColor == .systemBlue)
        #expect(marker.accessibilityLabel == "Auftrag 5. 1 Auftrag")
    }

    @Test func onlyAllModeIncludesBackendPointsAndKeepsInspectionFilters() throws {
        let jobs = [
            try OrderMapFixtures.job(1, title: "Spielplatz"),
            try OrderMapFixtures.job(2, ownerId: 2, title: "Spielplatz"),
            try OrderMapFixtures.job(3, status: "completed", title: "Spielplatz"),
            try OrderMapFixtures.job(4, title: "Heizung"),
        ]
        for mode in MapDisplayMode.allCases {
            let content = OrderMapInput(
                commissions: [try OrderMapFixtures.commission(1)], safetyInspections: jobs,
                points: [OrderMapFixtures.point], mode: mode, owner: .mine, status: .active,
                searchText: "Spielplatz", currentUserId: 1
            ).content()
            #expect(content.points == (mode == .all ? [OrderMapFixtures.point] : []))
            #expect(content.counts.inspections == (mode == .commissions ? 0 : 1))
            #expect(content.counts.commissions == (mode == .safetyInspections ? 0 : 1))
        }
    }

    @Test func missingAndInvalidCoordinatesNeverBecomeAnnotations() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let invalid = try decoder.decode(Commission.self, from: Data(#"{"id":9,"local_status":"open","positions":[],"latitude":"NaN","longitude":7}"#.utf8))
        let content = OrderMapContent(
            commissions: [invalid, try OrderMapFixtures.commission(1, latitude: nil), try OrderMapFixtures.commission(2, longitude: 181)],
            safetyInspections: [try OrderMapFixtures.job(3, latitude: nil), try OrderMapFixtures.job(4, latitude: 91)],
            points: [MapPoint(id: 8, title: "Ungültig", description: nil, latitude: .infinity, longitude: 7, logoPath: nil)]
        )
        #expect(content.locations.isEmpty)
        #expect(content.points.isEmpty)
        #expect(content.counts.total == 0)
        #expect(ClusteredOrderMapView.Coordinator.boundingRect([CLLocationCoordinate2D(latitude: .nan, longitude: 7)], minimumMeters: 1000) == nil)
    }

    @Test func twoThousandInspectionsKeepAnnotationIdentityAndTheChosenViewportOnUpdates() throws {
        var jobs = try OrderMapFixtures.jobs(count: 2000)
        let content = OrderMapContent(safetyInspections: jobs, points: [OrderMapFixtures.point])
        #expect(content.locations.count == 2000)
        #expect(content.counts.inspections == 2000)
        let coordinator = makeCoordinator()
        let map = ClusteredOrderMapView.makeMapView(coordinator: coordinator)
        map.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        let request = OrderMapCameraRequest(action: .overview)
        coordinator.update(map, content: content, cameraRequest: request, showsUserLocation: false)
        let identities = coordinator.locations.mapValues { ObjectIdentifier($0) }
        map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.7, longitude: 7.6), latitudinalMeters: 3000, longitudinalMeters: 3000), animated: false)
        let viewport = map.visibleMapRect
        jobs[0].status = "in_progress"
        coordinator.update(map, content: OrderMapContent(safetyInspections: jobs, points: [OrderMapFixtures.point]), cameraRequest: request, showsUserLocation: false)
        #expect(coordinator.locations.mapValues { ObjectIdentifier($0) } == identities)
        #expect(coordinator.locations.count == 2000)
        #expect(coordinator.locations[content.locations.first!.id]?.location.safetyInspections.first?.status == "in_progress")
        #expect(MKMapRectEqualToRect(map.visibleMapRect, viewport))
        #expect(!map.showsUserLocation)
        #expect(coordinator.mapView(map, viewFor: map.userLocation) == nil)
        ClusteredOrderMapView.dismantleUIView(map, coordinator: coordinator)
        #expect(map.delegate == nil)
        #expect(!map.showsUserLocation)
    }

    @Test func initialOverviewIncludesAllSourcesButLaterAutomaticRequestsRespectTheChosenViewport() throws {
        let coordinator = makeCoordinator()
        let map = ClusteredOrderMapView.makeMapView(coordinator: coordinator)
        map.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        coordinator.update(map, content: OrderMapContent(points: [OrderMapFixtures.point]), cameraRequest: OrderMapCameraRequest(action: .overview, isAutomatic: true), showsUserLocation: false)
        let content = OrderMapContent(safetyInspections: [try OrderMapFixtures.job(1, latitude: 52.5)], points: [OrderMapFixtures.point])
        coordinator.update(map, content: content, cameraRequest: OrderMapCameraRequest(action: .overview, isAutomatic: true), showsUserLocation: false)
        #expect(map.visibleMapRect.insetBy(dx: -1, dy: -1).contains(MKMapPoint(CLLocationCoordinate2D(latitude: 52.5, longitude: 7.52))))
        coordinator.update(map, content: content, cameraRequest: OrderMapCameraRequest(action: .overview), showsUserLocation: false)
        map.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.7, longitude: 7.6), latitudinalMeters: 3000, longitudinalMeters: 3000), animated: false)
        let viewport = map.visibleMapRect
        coordinator.update(map, content: content, cameraRequest: OrderMapCameraRequest(action: .overview, isAutomatic: true), showsUserLocation: false)
        #expect(MKMapRectEqualToRect(map.visibleMapRect, viewport))
    }

    @Test func mapKitAutomaticallyClustersTwoThousandPositionsOnScreen() async throws {
        let window = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow })
        let host = try #require(window.rootViewController?.view)
        let coordinator = makeCoordinator()
        let observer = ClusterObserver(coordinator: coordinator)
        let map = ClusteredOrderMapView.makeMapView(coordinator: coordinator)
        map.delegate = observer
        map.frame = host.bounds
        host.addSubview(map)
        defer {
            ClusteredOrderMapView.dismantleUIView(map, coordinator: coordinator)
            map.removeFromSuperview()
        }
        let content = OrderMapContent(safetyInspections: try OrderMapFixtures.jobs(count: 2000))
        coordinator.update(map, content: content, cameraRequest: OrderMapCameraRequest(action: .overview), showsUserLocation: false)
        map.layoutIfNeeded()
        for _ in 0..<100 {
            if observer.largestCluster > 1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(content.counts.inspections == 2000)
        #expect(observer.largestCluster > 1)
    }

    @Test func changedCoordinatesRemoveTheOldPositionAndKeepLogoPointsSeparate() throws {
        let coordinator = makeCoordinator()
        let map = ClusteredOrderMapView.makeMapView(coordinator: coordinator)
        let first = OrderMapContent(safetyInspections: [try OrderMapFixtures.job(1)], points: [OrderMapFixtures.point])
        let request = OrderMapCameraRequest(action: .overview)
        coordinator.update(map, content: first, cameraRequest: request, showsUserLocation: false)
        let previous = try #require(coordinator.locations.values.first)
        let point = try #require(coordinator.points[7])
        let marker = try #require(coordinator.mapView(map, viewFor: point))
        #expect(marker.clusteringIdentifier == nil)
        #expect(marker.displayPriority == .required)
        let changed = OrderMapContent(safetyInspections: [try OrderMapFixtures.job(1, latitude: 51.8)], points: [OrderMapFixtures.point])
        coordinator.update(map, content: changed, cameraRequest: request, showsUserLocation: false)
        #expect(coordinator.locations.count == 1)
        #expect(coordinator.locations[previous.location.id] == nil)
        #expect(!map.annotations.contains { ($0 as AnyObject) === previous })
        #expect(coordinator.points[7] === point)
    }

    @Test func inspectionTargetsIncludingPlaygroundsSortByDistanceBeforeTheirNames() throws {
        let near = try OrderMapFixtures.job(1, title: "Ziel Z", level: "playground")
        let far = try OrderMapFixtures.job(2, latitude: 51.7, title: "Ziel A", level: "playground")
        let missing = try OrderMapFixtures.job(3, latitude: nil, title: "Ziel B")
        let grouped = InspectionBuildingGroup.sortedByDistance([missing, far, near]) { $0.latitude == 51.61 ? 100 : 1000 }
        #expect(grouped.map(\.id.objectId) == [1, 2, 3])
        let fallback = InspectionBuildingGroup.sortedByDistance([near, far, missing]) { _ in nil }
        #expect(fallback.map(\.id.objectId) == [2, 3, 1])
    }

    @Test func boundingRectIncludesAllPositionsAndHasUsableDimensionsForOnePosition() throws {
        let coordinates = [CLLocationCoordinate2D(latitude: 51.61, longitude: 7.52), CLLocationCoordinate2D(latitude: 51.7, longitude: 7.6)]
        let rect = try #require(ClusteredOrderMapView.Coordinator.boundingRect(coordinates, minimumMeters: 1000))
        #expect(coordinates.allSatisfy { rect.insetBy(dx: -1, dy: -1).contains(MKMapPoint($0)) })
        let single = try #require(ClusteredOrderMapView.Coordinator.boundingRect([coordinates[0]], minimumMeters: 1000))
        #expect(single.width.isFinite && single.width > 0)
        #expect(single.height.isFinite && single.height > 0)
    }

    private func makeCoordinator() -> ClusteredOrderMapView.Coordinator {
        ClusteredOrderMapView.Coordinator(
            apiClient: APIClient(baseURL: URL(string: "https://example.invalid")!),
            onLocationUpdate: { _ in }, onSelectLocations: { _ in }, onSelectPoint: { _ in }
        )
    }

    private final class ClusterObserver: NSObject, MKMapViewDelegate {
        let coordinator: ClusteredOrderMapView.Coordinator
        private(set) var largestCluster = 0

        init(coordinator: ClusteredOrderMapView.Coordinator) {
            self.coordinator = coordinator
            super.init()
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            coordinator.mapView(mapView, viewFor: annotation)
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            for view in views {
                if let cluster = view.annotation as? MKClusterAnnotation {
                    largestCluster = max(largestCluster, cluster.memberAnnotations.count)
                }
            }
        }
    }
}
