import CoreLocation
import Foundation
import Testing
@testable import WattNu

@Suite(.serialized)
@MainActor
struct PlaygroundCoordinateTests {
    @Test func locationMustBeFreshValidAndAccurate() {
        let now = Date()
        func location(latitude: Double = 51.61, accuracy: Double = 10, age: Double = 0) -> CLLocation {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: 7.52), altitude: 0,
                       horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: now.addingTimeInterval(-age))
        }
        #expect(PlaygroundLocationCapture.isUsable(location(), requestedAt: now, now: now))
        #expect(PlaygroundLocationCapture.isUsable(location(accuracy: 50), requestedAt: now, now: now))
        for value in [location(accuracy: -1), location(accuracy: 51), location(accuracy: .nan),
                      location(latitude: 91), location(latitude: .nan), location(age: 1), location(age: -60)] {
            #expect(!PlaygroundLocationCapture.isUsable(value, requestedAt: now, now: now))
        }
        #expect(!PlaygroundLocationCapture.isUsable(location(age: 16), requestedAt: now.addingTimeInterval(-20), now: now))
    }

    @Test func coordinateUpdatePreservesInspectionContentAndUnrelatedPositions() throws {
        let job = try PlaygroundCoordinateFixtures.job()
        let update = PlaygroundCoordinateFixtures.update
        let updated = update.applying(to: job)
        #expect(updated.object.latitude == 51.62)
        #expect(updated.object.longitude == 7.53)
        #expect(updated.playground?.coordinateToken == "new-token")
        #expect(updated.overallNote == job.overallNote)
        #expect(updated.results == job.results)
        #expect(updated.status == job.status)
        #expect(updated.playground?.scopeVersion == job.playground?.scopeVersion)
        let excluded = PlaygroundCoordinateUpdate(playgroundId: 7, latitude: 0, longitude: 0, coordinateToken: "latest", updatedJobIds: [])
        #expect(excluded.applying(to: job).object.latitude == job.object.latitude)
        let other = try InspectionCategoryLayoutFixtures.jobs()[0]
        #expect(update.applying(to: other) == other)
    }

    @Test func coordinateRequestAndConflictTokenSurviveCoding() throws {
        let request = PlaygroundCoordinateRequest(latitude: 51.61, longitude: 7.52, coordinateToken: "initial-token")
        let payload = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        #expect(payload["coordinate_token"] as? String == "initial-token")
        #expect(payload["latitude"] as? Double == 51.61)
        let job = try PlaygroundCoordinateFixtures.job()
        let restored = try JSONDecoder().decode(SafetyInspectionJob.self, from: JSONEncoder().encode(job))
        #expect(restored.playground?.coordinateToken == "initial-token")
    }

    @Test func savingUpdatesOfflineDetailsAndListsWithoutLosingPendingVisits() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaygroundCoordinateURLProtocol.self]
        let networkSession = URLSession(configuration: configuration)
        let baseURL = URL(string: "https://coordinates-\(UUID().uuidString.lowercased()).example.invalid")!
        let store = SafetyInspectionOfflineStore()
        store.setActive(false)
        defer { store.stop(); networkSession.invalidateAndCancel() }
        let user = InspectionCategoryLayoutFixtures.user
        try store.bind(user: user, baseURL: baseURL, token: "test", session: networkSession)
        _ = try await store.fetchJobs(status: "active", scope: "mine", overdue: false, userId: nil, refresh: true)
        _ = try await store.fetchJob(1)
        try store.recordVisit(jobIds: [1], blocked: true, note: "Kein Zugang", followUpOn: nil)
        let pendingCount = store.pendingCount
        try await store.updatePlaygroundCoordinates(jobId: 1, latitude: 51.62, longitude: 7.53, coordinateToken: "initial-token")
        let cached = try #require(try store.cachedJob(1))
        #expect(cached.object.latitude == 51.62)
        #expect(cached.playground?.coordinateToken == "new-token")
        #expect(cached.visit?.note == "Kein Zugang")
        #expect(store.pendingCount == pendingCount)
        let listing = try #require(try store.cachedJobs(status: "active", scope: "mine", userId: nil))
        #expect(listing.first?.object.longitude == 7.53)
        store.stop()
        try store.bind(user: user, baseURL: baseURL, token: "fail", session: networkSession)
        do {
            try await store.updatePlaygroundCoordinates(jobId: 1, latitude: 0, longitude: 0, coordinateToken: "new-token")
            Issue.record("Die Offline-Anfrage hätte scheitern müssen.")
        } catch {
            #expect((error as? APIError)?.httpStatusCode == 503)
        }
        let restored = try #require(try store.cachedJob(1))
        #expect(restored.object.latitude == 51.62)
        #expect(restored.visit?.note == "Kein Zugang")
        #expect(store.pendingCount == pendingCount)
    }
}

@MainActor
private enum PlaygroundCoordinateFixtures {
    static let update = PlaygroundCoordinateUpdate(playgroundId: 7, latitude: 51.62, longitude: 7.53, coordinateToken: "new-token", updatedJobIds: [1])

    static func job() throws -> SafetyInspectionJob {
        let base = try InspectionCategoryLayoutFixtures.jobs()[0]
        var payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as! [String: Any]
        var object = payload["object"] as! [String: Any]
        object["level"] = "playground"
        object["local_id"] = 7
        object.removeValue(forKey: "erp_id")
        payload["object"] = object
        payload["overall_note"] = "Lokaler Hinweis"
        payload["results"] = []
        payload["playground"] = ["id": 7, "name": "Testspielplatz", "scope_version": 3,
                                 "coordinate_token": "initial-token", "supplements": [], "has_pending_supplements": false]
        return try JSONDecoder().decode(SafetyInspectionJob.self, from: JSONSerialization.data(withJSONObject: payload))
    }
}

private final class PlaygroundCoordinateURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasPrefix("coordinates-") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Task { @MainActor in
            do {
                let isUpdate = request.url?.path.hasSuffix("/playground-coordinates") == true
                let status = isUpdate && request.value(forHTTPHeaderField: "Authorization") == "Bearer fail" ? 503 : 200
                let data: Data
                if isUpdate {
                    #expect(request.httpMethod == "PATCH")
                    #expect(request.value(forHTTPHeaderField: "X-WattNu-Playgrounds") == "1")
                    if status == 200 {
                        let item = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PlaygroundCoordinateFixtures.update))
                        data = try JSONSerialization.data(withJSONObject: ["item": item])
                    } else {
                        data = Data("{\"message\":\"Keine Verbindung\"}".utf8)
                    }
                } else {
                    let job = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PlaygroundCoordinateFixtures.job()))
                    data = try JSONSerialization.data(withJSONObject: ["items": [job], "unavailable_ids": []])
                }
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}
