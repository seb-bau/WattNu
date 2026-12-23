import MapKit
import SwiftUI

struct OrderMapCameraRequest: Equatable {
    enum Action: Equatable { case overview, userLocation }
    let id = UUID()
    let action: Action
    var isAutomatic = false
}

final class OrderMapLocationAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    private(set) var location: OrderMapLocation
    @objc dynamic var title: String?
    @objc dynamic var subtitle: String?

    init(location: OrderMapLocation) {
        self.location = location
        coordinate = location.coordinate
        title = location.title
        subtitle = OrderMapCounts(locations: [location]).summary
        super.init()
    }

    func update(_ location: OrderMapLocation) {
        self.location = location
        title = location.title
        subtitle = OrderMapCounts(locations: [location]).summary
    }
}

final class OrderMapPointAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let point: MapPoint
    var title: String? { point.title }

    init(point: MapPoint, coordinate: CLLocationCoordinate2D) {
        self.point = point
        self.coordinate = coordinate
        super.init()
    }
}

final class OrderMapMarkerView: MKMarkerAnnotationView {
    static let reuseIdentifier = "order-location"
    static let clusterReuseIdentifier = MKMapViewDefaultClusterAnnotationViewReuseIdentifier

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        clusteringIdentifier = reuseIdentifier == Self.reuseIdentifier ? "orders" : nil
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        if let location = annotation as? OrderMapLocationAnnotation {
            configure(locations: [location.location], isCluster: false)
        } else if let cluster = annotation as? MKClusterAnnotation {
            configure(locations: cluster.memberAnnotations.compactMap { ($0 as? OrderMapLocationAnnotation)?.location }, isCluster: true)
        }
    }

    func configure(locations: [OrderMapLocation], isCluster: Bool) {
        let counts = OrderMapCounts(locations: locations)
        clusteringIdentifier = isCluster ? nil : "orders"
        collisionMode = .circle
        displayPriority = isCluster ? .defaultHigh : .defaultLow
        titleVisibility = .hidden
        subtitleVisibility = .hidden
        canShowCallout = false
        animatesWhenAdded = false
        glyphTintColor = .white
        if counts.hasOverdueInspection {
            markerTintColor = .systemRed
        } else if counts.commissions > 0 && counts.inspections > 0 {
            markerTintColor = .systemPurple
        } else {
            markerTintColor = counts.inspections > 0 ? .systemOrange : .systemBlue
        }
        glyphText = counts.total > 1 ? String(counts.total) : nil
        glyphImage = counts.total > 1 ? nil : UIImage(systemName: counts.inspections > 0 ? "checklist" : "wrench.and.screwdriver.fill")
        isAccessibilityElement = true
        accessibilityTraits = .button
        if !isCluster, let location = locations.first, location.title != counts.summary {
            accessibilityLabel = "\(location.title). \(counts.summary)"
        } else {
            accessibilityLabel = counts.summary
        }
        accessibilityHint = isCluster ? "Vergrößert den Kartenbereich oder öffnet die enthaltenen Einträge" : "Öffnet die Einträge und die Navigation zu dieser Position"
        accessibilityIdentifier = isCluster ? "map.cluster" : "map.\(locations.first?.id ?? "location")"
    }
}

final class OrderMapPointAnnotationView: MKAnnotationView {
    static let reuseIdentifier = "backend-map-point"
    private let logoView = UIImageView()
    private var logoTask: Task<Void, Never>?
    private var representedPoint: MapPoint?

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        centerOffset = CGPoint(x: 0, y: -24)
        backgroundColor = .systemBackground
        layer.cornerRadius = 10
        layer.borderWidth = 2
        layer.borderColor = UIColor.systemTeal.cgColor
        logoView.frame = bounds.insetBy(dx: 6, dy: 6)
        logoView.contentMode = .scaleAspectFit
        logoView.tintColor = .systemTeal
        addSubview(logoView)
        clusteringIdentifier = nil
        displayPriority = .required
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Öffnet Informationen und Routenführung"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelLoading()
        representedPoint = nil
        logoView.image = nil
    }

    func cancelLoading() {
        logoTask?.cancel()
        logoTask = nil
    }

    func configure(point: MapPoint, apiClient: APIClient, cache: NSCache<NSString, UIImage>) {
        guard point != representedPoint else { return }
        representedPoint = point
        accessibilityLabel = point.title
        accessibilityIdentifier = "map.point.\(point.id)"
        logoTask?.cancel()
        logoView.image = UIImage(systemName: "mappin.circle.fill")
        guard let path = point.logoPath else { return }
        if let image = cache.object(forKey: path as NSString) {
            logoView.image = image
            return
        }
        logoTask = Task { [weak self] in
            do {
                let data = try await apiClient.downloadMapPointLogo(path: path)
                guard !Task.isCancelled, self?.representedPoint == point,
                      let image = UIImage(data: data) else { return }
                let thumbnail = image.preparingThumbnail(of: CGSize(width: 108, height: 108)) ?? image
                cache.setObject(thumbnail, forKey: path as NSString)
                self?.logoView.image = thumbnail
            } catch {}
        }
    }
}

final class OrderMapUIKitView: MKMapView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

struct ClusteredOrderMapView: UIViewRepresentable {
    let content: OrderMapContent
    let cameraRequest: OrderMapCameraRequest
    let showsUserLocation: Bool
    let apiClient: APIClient
    let onLocationUpdate: (CLLocation) -> Void
    let onSelectLocations: ([OrderMapLocation]) -> Void
    let onSelectPoint: (MapPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(apiClient: apiClient, onLocationUpdate: onLocationUpdate, onSelectLocations: onSelectLocations, onSelectPoint: onSelectPoint)
    }

    func makeUIView(context: Context) -> OrderMapUIKitView {
        Self.makeMapView(coordinator: context.coordinator)
    }

    static func makeMapView(coordinator: Coordinator) -> OrderMapUIKitView {
        let view = OrderMapUIKitView(frame: .zero)
        view.register(OrderMapMarkerView.self, forAnnotationViewWithReuseIdentifier: OrderMapMarkerView.reuseIdentifier)
        view.register(OrderMapMarkerView.self, forAnnotationViewWithReuseIdentifier: OrderMapMarkerView.clusterReuseIdentifier)
        view.register(OrderMapPointAnnotationView.self, forAnnotationViewWithReuseIdentifier: OrderMapPointAnnotationView.reuseIdentifier)
        view.delegate = coordinator
        view.accessibilityIdentifier = "orders.map"
        view.onLayout = { [weak view, weak coordinator] in
            guard let view else { return }
            coordinator?.applyCameraRequest(to: view)
        }
        return view
    }

    func updateUIView(_ view: OrderMapUIKitView, context: Context) {
        context.coordinator.onLocationUpdate = onLocationUpdate
        context.coordinator.onSelectLocations = onSelectLocations
        context.coordinator.onSelectPoint = onSelectPoint
        context.coordinator.update(view, content: content, cameraRequest: cameraRequest, showsUserLocation: showsUserLocation)
    }

    static func dismantleUIView(_ view: OrderMapUIKitView, coordinator: Coordinator) {
        for annotation in view.annotations {
            (view.view(for: annotation) as? OrderMapPointAnnotationView)?.cancelLoading()
        }
        view.onLayout = nil
        view.delegate = nil
        view.setUserTrackingMode(.none, animated: false)
        view.showsUserLocation = false
        view.removeAnnotations(view.annotations)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        let apiClient: APIClient
        var onLocationUpdate: (CLLocation) -> Void
        var onSelectLocations: ([OrderMapLocation]) -> Void
        var onSelectPoint: (MapPoint) -> Void
        private(set) var locations: [String: OrderMapLocationAnnotation] = [:]
        private(set) var points: [Int: OrderMapPointAnnotation] = [:]
        private var contentId: UUID?
        private var cameraRequestId: UUID?
        private var pendingCameraAction: OrderMapCameraRequest.Action?
        private var hasUserChosenViewport = false
        private let logoCache = NSCache<NSString, UIImage>()
        private func padding(for map: MKMapView) -> UIEdgeInsets {
            let vertical = min(64, map.bounds.height * 0.2)
            let horizontal = min(48, map.bounds.width * 0.2)
            return UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        }

        init(apiClient: APIClient, onLocationUpdate: @escaping (CLLocation) -> Void, onSelectLocations: @escaping ([OrderMapLocation]) -> Void, onSelectPoint: @escaping (MapPoint) -> Void) {
            self.apiClient = apiClient
            self.onLocationUpdate = onLocationUpdate
            self.onSelectLocations = onSelectLocations
            self.onSelectPoint = onSelectPoint
            logoCache.countLimit = 64
            super.init()
        }

        func update(_ map: MKMapView, content: OrderMapContent, cameraRequest: OrderMapCameraRequest, showsUserLocation: Bool) {
            if map.showsUserLocation != showsUserLocation {
                map.showsUserLocation = showsUserLocation
                if !showsUserLocation { map.setUserTrackingMode(.none, animated: false) }
            }
            if contentId != content.id {
                apply(content, to: map)
                contentId = content.id
            }
            if cameraRequestId != cameraRequest.id {
                cameraRequestId = cameraRequest.id
                if !cameraRequest.isAutomatic || !hasUserChosenViewport {
                    pendingCameraAction = cameraRequest.action
                }
                if !cameraRequest.isAutomatic { hasUserChosenViewport = true }
            }
            applyCameraRequest(to: map)
        }

        private func apply(_ content: OrderMapContent, to map: MKMapView) {
            let incomingLocations = Set(content.locations.map(\.id))
            let incomingPoints = Set(content.points.map(\.id))
            var removed: [any MKAnnotation] = []
            var added: [any MKAnnotation] = []
            for id in Array(locations.keys) where !incomingLocations.contains(id) {
                if let annotation = locations.removeValue(forKey: id) { removed.append(annotation) }
            }
            for id in Array(points.keys) where !incomingPoints.contains(id) {
                if let annotation = points.removeValue(forKey: id) { removed.append(annotation) }
            }
            for location in content.locations {
                if let annotation = locations[location.id] {
                    if annotation.location != location {
                        annotation.update(location)
                        removed.append(annotation)
                        added.append(annotation)
                    }
                } else {
                    let annotation = OrderMapLocationAnnotation(location: location)
                    locations[location.id] = annotation
                    added.append(annotation)
                }
            }
            for point in content.points {
                guard points[point.id]?.point != point, let coordinate = point.coordinate else { continue }
                if let previous = points[point.id] { removed.append(previous) }
                let annotation = OrderMapPointAnnotation(point: point, coordinate: coordinate)
                points[point.id] = annotation
                added.append(annotation)
            }
            map.removeAnnotations(removed)
            map.addAnnotations(added)
        }

        func applyCameraRequest(to map: MKMapView) {
            guard let action = pendingCameraAction, map.bounds.width > 0, map.bounds.height > 0 else { return }
            switch action {
            case .userLocation:
                guard map.showsUserLocation else { return }
                pendingCameraAction = nil
                map.setUserTrackingMode(.follow, animated: true)
            case .overview:
                let coordinates = locations.values.map(\.coordinate) + points.values.map(\.coordinate)
                guard let rect = Self.boundingRect(coordinates, minimumMeters: 1000) else { return }
                pendingCameraAction = nil
                map.setUserTrackingMode(.none, animated: false)
                map.setVisibleMapRect(rect, edgePadding: padding(for: map), animated: false)
            }
        }

        static func boundingRect(_ coordinates: [CLLocationCoordinate2D], minimumMeters: Double) -> MKMapRect? {
            let valid = coordinates.filter(OrderMapContent.isValid)
            guard let first = valid.first else { return nil }
            let points = valid.map { MKMapPoint($0) }.filter { $0.x.isFinite && $0.y.isFinite }
            guard !points.isEmpty else { return nil }
            let rect = points.reduce(MKMapRect.null) { result, point in
                result.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
            }
            let span = minimumMeters * MKMapPointsPerMeterAtLatitude(max(-85, min(85, first.latitude)))
            return rect.insetBy(dx: -max(0, span - rect.width) / 2, dy: -max(0, span - rect.height) / 2)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let location = annotation as? OrderMapLocationAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: OrderMapMarkerView.reuseIdentifier, for: annotation) as! OrderMapMarkerView
                view.configure(locations: [location.location], isCluster: false)
                return view
            }
            if let cluster = annotation as? MKClusterAnnotation {
                let locations = cluster.memberAnnotations.compactMap { ($0 as? OrderMapLocationAnnotation)?.location }
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: OrderMapMarkerView.clusterReuseIdentifier, for: annotation) as! OrderMapMarkerView
                view.configure(locations: locations, isCluster: true)
                return view
            }
            if let point = annotation as? OrderMapPointAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: OrderMapPointAnnotationView.reuseIdentifier, for: annotation) as! OrderMapPointAnnotationView
                view.configure(point: point.point, apiClient: apiClient, cache: logoCache)
                return view
            }
            return nil
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let annotation = view.annotation else { return }
            hasUserChosenViewport = true
            mapView.deselectAnnotation(annotation, animated: false)
            if let location = annotation as? OrderMapLocationAnnotation {
                onSelectLocations([location.location])
            } else if let point = annotation as? OrderMapPointAnnotation {
                onSelectPoint(point.point)
            } else if let cluster = annotation as? MKClusterAnnotation {
                let locations = cluster.memberAnnotations.compactMap { ($0 as? OrderMapLocationAnnotation)?.location }
                guard let rect = Self.boundingRect(locations.map(\.coordinate), minimumMeters: 60) else { return }
                let padding = padding(for: mapView)
                let fitted = mapView.mapRectThatFits(rect, edgePadding: padding)
                let current = mapView.visibleMapRect
                if fitted.width < current.width * 0.8 || fitted.height < current.height * 0.8 {
                    mapView.setUserTrackingMode(.none, animated: false)
                    mapView.setVisibleMapRect(rect, edgePadding: padding, animated: true)
                } else {
                    onSelectLocations(locations.sorted { $0.id < $1.id })
                }
            }
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard mapView.showsUserLocation, let location = userLocation.location else { return }
            Task { @MainActor [weak self] in
                self?.onLocationUpdate(location)
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            guard !hasUserChosenViewport else { return }
            if Self.isInteracting(with: mapView) { hasUserChosenViewport = true }
        }

        private static func isInteracting(with view: UIView) -> Bool {
            (view.gestureRecognizers ?? []).contains { $0.state == .began || $0.state == .changed }
                || view.subviews.contains { isInteracting(with: $0) }
        }
    }
}
