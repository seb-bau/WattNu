import CoreLocation
import Foundation

struct MapPoint: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let description: String?
    let latitude: Double
    let longitude: Double
    let logoPath: String?

    enum CodingKeys: String, CodingKey {
        case id, title, description, latitude, longitude
        case logoPath = "logo_path"
    }

    var coordinate: CLLocationCoordinate2D? {
        let value = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return latitude.isFinite && longitude.isFinite && CLLocationCoordinate2DIsValid(value) ? value : nil
    }

    var directionsURL: URL? {
        guard coordinate != nil else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "daddr", value: "\(latitude),\(longitude)")]
        return components?.url
    }
}
