import SwiftUI
import UIKit

struct MapPointLogoView: View {
    @EnvironmentObject private var session: SessionStore
    let point: MapPoint
    @State private var logo: UIImage?

    var body: some View {
        Group {
            if let logo {
                Image(uiImage: logo).resizable().scaledToFit()
            } else {
                Image(systemName: "mappin.circle.fill")
                    .resizable().scaledToFit()
                    .foregroundStyle(.teal)
            }
        }
        .accessibilityHidden(true)
        .task(id: point.logoPath) {
            logo = nil
            guard let path = point.logoPath else { return }
            do {
                let data = try await session.apiClient.downloadMapPointLogo(path: path)
                guard !Task.isCancelled else { return }
                logo = UIImage(data: data)
            } catch {}
        }
    }
}

struct MapPointDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let point: MapPoint

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MapPointLogoView(point: point)
                        .frame(width: 72, height: 72)
                    Text(point.title).font(.headline)
                    if let description = point.description, !description.isEmpty {
                        Text(description).textSelection(.enabled)
                    }
                }
                if let url = point.directionsURL {
                    Link(destination: url) {
                        Label("Route anzeigen", systemImage: "location.fill")
                    }
                }
            }
            .navigationTitle("Kartenpunkt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
    }
}
