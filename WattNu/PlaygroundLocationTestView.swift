#if DEBUG
import CoreLocation
import Foundation
import SwiftUI

struct PlaygroundLocationTestView: View {
    @State private var captureCount = 0
    @State private var saveCount = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("Spielplatzstandort") {
                    PlaygroundLocationButton(playgroundName: "Testspielplatz", requestLocation: {
                        captureCount += 1
                        if ProcessInfo.processInfo.arguments.contains("--location-error") {
                            throw PlaygroundLocationError.permissionDenied
                        }
                        return CLLocation(latitude: 51.61, longitude: 7.52)
                    }) { location in
                        if ProcessInfo.processInfo.arguments.contains("--save-error") {
                            throw URLError(.notConnectedToInternet)
                        }
                        saveCount += 1
                    }
                }
                Text("Ermittlungen: \(captureCount)")
                    .accessibilityIdentifier("playground.test.captureCount")
                Text("Gespeichert: \(saveCount)")
                    .accessibilityIdentifier("playground.test.saveCount")
            }
            .navigationTitle("Spielplatz")
        }
    }
}
#endif
