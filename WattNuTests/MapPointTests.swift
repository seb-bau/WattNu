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
        let url = try #require(point.directionsURL)
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "51.614,7.529")
    }

    @Test func invalidCoordinatesNeverReachTheMapOrDirections() {
        for coordinates in [(91.0, 7.0), (51.0, -181.0), (Double.nan, 7.0), (51.0, Double.infinity)] {
            let point = MapPoint(id: 1, title: "Kartenpunkt", description: nil, latitude: coordinates.0, longitude: coordinates.1, logoPath: nil)
            #expect(point.coordinate == nil)
            #expect(point.directionsURL == nil)
        }
    }
}
