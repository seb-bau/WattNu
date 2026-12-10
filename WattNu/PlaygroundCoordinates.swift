import Combine
import CoreLocation
import Foundation
import SwiftUI

struct PlaygroundCoordinateRequest: Encodable {
    let latitude: Double
    let longitude: Double
    let coordinateToken: String

    enum CodingKeys: String, CodingKey {
        case latitude, longitude
        case coordinateToken = "coordinate_token"
    }
}

struct PlaygroundCoordinateUpdate: Codable {
    let playgroundId: Int
    let latitude: Double
    let longitude: Double
    let coordinateToken: String
    let updatedJobIds: [Int]

    enum CodingKeys: String, CodingKey {
        case latitude, longitude
        case playgroundId = "playground_id"
        case coordinateToken = "coordinate_token"
        case updatedJobIds = "updated_job_ids"
    }

    func applying(to job: SafetyInspectionJob) -> SafetyInspectionJob {
        guard job.object.level == "playground", job.playground?.id == playgroundId else { return job }
        var updated = job
        updated.playground?.coordinateToken = coordinateToken
        if updatedJobIds.contains(job.id) {
            updated.object.latitude = latitude
            updated.object.longitude = longitude
            updated.object.hasCoordinates = true
        }
        return updated
    }
}

enum PlaygroundLocationError: LocalizedError {
    case permissionDenied, servicesDisabled, preciseLocationRequired, unavailable

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Bitte erlauben Sie WattNu in den iOS-Einstellungen den Standortzugriff beim Verwenden der App."
        case .servicesDisabled:
            return "Bitte aktivieren Sie die Ortungsdienste in den iOS-Einstellungen."
        case .preciseLocationRequired:
            return "Bitte aktivieren Sie für WattNu in den iOS-Einstellungen die Option „Genauer Standort“."
        case .unavailable:
            return "Es konnte keine aktuelle Position mit höchstens 50 Metern Abweichung ermittelt werden. Bitte versuchen Sie es im Freien erneut."
        }
    }
}

@MainActor
final class PlaygroundLocationCapture: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var isLocating = false
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var requestedAt = Date.distantFuture

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
    }

    static func isUsable(_ location: CLLocation, requestedAt: Date, now: Date = Date()) -> Bool {
        CLLocationCoordinate2DIsValid(location.coordinate)
            && location.coordinate.latitude.isFinite
            && location.coordinate.longitude.isFinite
            && location.horizontalAccuracy.isFinite
            && (0...50).contains(location.horizontalAccuracy)
            && location.timestamp >= requestedAt
            && abs(location.timestamp.timeIntervalSince(now)) <= 15
    }

    func capture() async throws -> CLLocation {
        guard CLLocationManager.locationServicesEnabled() else { throw PlaygroundLocationError.servicesDisabled }
        guard continuation == nil else { throw PlaygroundLocationError.unavailable }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                isLocating = true
                if manager.authorizationStatus == .notDetermined {
                    manager.requestWhenInUseAuthorization()
                } else {
                    beginUpdating()
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.finish(.failure(CancellationError()))
            }
        }
    }

    private func beginUpdating() {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard manager.accuracyAuthorization == .fullAccuracy else {
                finish(.failure(PlaygroundLocationError.preciseLocationRequired))
                return
            }
            guard timeoutTask == nil else { return }
            requestedAt = Date()
            manager.startUpdatingLocation()
            timeoutTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
                self?.finish(.failure(PlaygroundLocationError.unavailable))
            }
        case .denied, .restricted:
            finish(.failure(PlaygroundLocationError.permissionDenied))
        case .notDetermined:
            break
        @unknown default:
            finish(.failure(PlaygroundLocationError.unavailable))
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        beginUpdating()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last(where: { Self.isUsable($0, requestedAt: requestedAt) }) {
            finish(.success(location))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .locationUnknown { return }
        finish(.failure((error as? CLError)?.code == .denied
            ? PlaygroundLocationError.permissionDenied : PlaygroundLocationError.unavailable))
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        manager.stopUpdatingLocation()
        timeoutTask?.cancel()
        timeoutTask = nil
        let pending = continuation
        continuation = nil
        isLocating = false
        pending?.resume(with: result)
    }
}

struct PlaygroundLocationButton: View {
    let playgroundName: String
    var requestLocation: (() async throws -> CLLocation)? = nil
    let save: (CLLocation) async throws -> Void

    @StateObject private var locationCapture = PlaygroundLocationCapture()
    @State private var confirmationPresented = false
    @State private var isUpdating = false
    @State private var resultMessage: String?
    @State private var didSave = false

    var body: some View {
        Button {
            confirmationPresented = true
        } label: {
            if isUpdating {
                HStack {
                    ProgressView()
                    Text(locationCapture.isLocating ? "Standort wird ermittelt …" : "Standort wird gespeichert …")
                }
            } else {
                Label("Aktuellen Standort übernehmen", systemImage: "location.fill")
            }
        }
        .disabled(isUpdating)
        .accessibilityIdentifier("playground.captureLocation")
        .confirmationDialog("Standort für „\(playgroundName)“ übernehmen?", isPresented: $confirmationPresented, titleVisibility: .visible) {
            Button("Standort übernehmen", role: .destructive) { isUpdating = true }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die aktuelle GPS-Position dieses Geräts wird dauerhaft als Standort des Spielplatzes gespeichert. Vorhandene Koordinaten werden ersetzt und passende offene Prüfungen aktualisiert. Bitte stehen Sie direkt auf dem Spielplatz. Zum Speichern ist eine Internetverbindung erforderlich.")
        }
        .task(id: isUpdating) {
            guard isUpdating else { return }
            defer { isUpdating = false }
            do {
                let location: CLLocation
                if let requestLocation {
                    location = try await requestLocation()
                } else {
                    location = try await locationCapture.capture()
                }
                try Task.checkCancellation()
                try await save(location)
                didSave = true
                resultMessage = "Die GPS-Koordinaten des Spielplatzes wurden gespeichert."
            } catch {
                guard !Task.isCancelled, !error.isRequestCancellation else { return }
                didSave = false
                resultMessage = "Die Standortübernahme konnte nicht abgeschlossen werden. \(error.localizedDescription)"
            }
        }
        .alert(didSave ? "Standort gespeichert" : "Standortübernahme fehlgeschlagen", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("OK", role: .cancel) { resultMessage = nil }
        } message: {
            Text(resultMessage ?? "")
        }
    }
}
