import CoreLocation
import Foundation
import Testing
@testable import WattNu

@MainActor
struct MapPointTests {
    @Test func backendPointIncludesOwnLogoAndDirections() throws {
        let data = Data(#"{"id":7,"title":"Ladestation","description":"Zwei Ladepunkte","latitude":51.614,"longitude":7.529,"logo_path":"/api/map-points/7/logo/abc"}"#.utf8)
        let point = try JSONDecoder().decode(MapPoint.self, from: data)
        #expect(point.coordinate?.latitude == 51.614)
        #expect(point.logoPath == "/api/map-points/7/logo/abc")
        let directions = try #require(MapDirections(coordinate: point.coordinate))
        #expect(directions.navigationURL.scheme == "geo-navigation")
        #expect(directions.appleMapsURL.scheme == "https")
        #expect(directions.appleMapsURL.host == "maps.apple.com")
        for url in [directions.navigationURL, directions.appleMapsURL] {
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(components.path == "/directions")
            #expect(components.queryItems == [URLQueryItem(name: "destination", value: "51.614,7.529")])
        }
    }

    @Test func addressNavigationKeepsSpecialCharactersInOneDestination() throws {
        let address = "Straße A+B 4 & 6, Lünen"
        let directions = try #require(MapDirections(destination: address))
        for url in [directions.navigationURL, directions.appleMapsURL] {
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(components.queryItems == [URLQueryItem(name: "destination", value: address)])
            #expect(url.absoluteString.contains("%2B"))
        }
    }

    @Test func invalidCoordinatesNeverReachTheMapOrDirections() {
        #expect(MapDirections(coordinate: nil) == nil)
        for coordinates in [(91.0, 7.0), (51.0, -181.0), (Double.nan, 7.0), (51.0, Double.infinity)] {
            let point = MapPoint(id: 1, title: "Kartenpunkt", description: nil, latitude: coordinates.0, longitude: coordinates.1, logoPath: nil)
            #expect(point.coordinate == nil)
            let coordinate = CLLocationCoordinate2D(latitude: coordinates.0, longitude: coordinates.1)
            #expect(MapDirections(coordinate: coordinate) == nil)
        }
    }
}
