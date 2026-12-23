import CoreLocation
import Foundation
import SwiftUI

struct MapDirections {
    let navigationURL: URL
    let appleMapsURL: URL

    init?(coordinate: CLLocationCoordinate2D?) {
        guard let coordinate, OrderMapContent.isValid(coordinate) else { return nil }
        self.init(destination: "\(coordinate.latitude),\(coordinate.longitude)")
    }

    init?(destination: String) {
        var components = URLComponents()
        components.scheme = "geo-navigation"
        components.host = ""
        components.path = "/directions"
        components.queryItems = [URLQueryItem(name: "destination", value: destination)]
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        guard let navigationURL = components.url else { return nil }

        components.scheme = "https"
        components.host = "maps.apple.com"
        guard let appleMapsURL = components.url else { return nil }
        self.navigationURL = navigationURL
        self.appleMapsURL = appleMapsURL
    }

    func open(using openURL: OpenURLAction) {
        openURL(navigationURL) { accepted in
            if !accepted {
                openURL(appleMapsURL)
            }
        }
    }
}

struct MapNavigationButton: View {
    @Environment(\.openURL) private var openURL
    let coordinate: CLLocationCoordinate2D?

    var body: some View {
        if let directions = MapDirections(coordinate: coordinate) {
            Button {
                directions.open(using: openURL)
            } label: {
                Label("Navigation starten", systemImage: "location.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("map.navigate")
        }
    }
}
