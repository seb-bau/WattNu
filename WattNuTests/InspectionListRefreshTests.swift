import Foundation
import Testing
@testable import WattNu

@Suite(.serialized)
@MainActor
struct InspectionListRefreshTests {
    @Test func explicitRefreshWaitsForServerJobsAndUsersInsteadOfReturningCachedValues() async throws {
        try await withClient { client, backend in
            let first = try await client.fetchSafetyInspections()
            #expect(first.first?.object.address == "Prüfstand 1")
            let cached = try await client.fetchSafetyInspections()
            #expect(cached == first)
            #expect(backend.inspectionRequests == 1)

            let refreshed = try await client.fetchSafetyInspections(refresh: true)
            #expect(refreshed.first?.object.address == "Prüfstand 2")
            #expect(backend.inspectionRequests == 2)
            let stored = try await client.fetchSafetyInspections()
            #expect(stored == refreshed)
            #expect(backend.inspectionRequests == 2)

            let firstUsers = try await client.fetchSafetyInspectionUsers(refresh: true)
            let nextUsers = try await client.fetchSafetyInspectionUsers(refresh: true)
            #expect(firstUsers.first?.displayName == "Benutzer Stand 1")
            #expect(nextUsers.first?.displayName == "Benutzer Stand 2")
        }
    }

    @Test func offlineRefreshKeepsStoredJobsAndUsers() async throws {
        try await withClient { client, backend in
            let jobs = try await client.fetchSafetyInspections(refresh: true)
            let users = try await client.fetchSafetyInspectionUsers(refresh: true)
            backend.connectionError = URLError(.notConnectedToInternet)
            let offlineJobs = try await client.fetchSafetyInspections(refresh: true)
            let offlineUsers = try await client.fetchSafetyInspectionUsers(refresh: true)
            #expect(offlineJobs == jobs)
            #expect(offlineUsers == users)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func offlineCompletionUsesTheEnteredTotal(requiresDuration: Bool, hasSuggestion: Bool) async throws {
        try await withClient { client, backend in
            let job = try InspectionCategoryLayoutFixtures.jobs()[0]
            #expect(job.suggestedDurationMinutes == nil)
            let data = try JSONEncoder().encode(job)
            var item = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            item["template"] = ["id": 1, "name": "Prüfplan", "version": 1, "requires_duration": requiresDuration]
            let suggestion: Int? = hasSuggestion ? 45 : nil
            if let suggestion {
                item["suggested_duration_minutes"] = suggestion
            } else {
                item["suggested_duration_minutes"] = NSNull()
            }
            item["results"] = [[
                "id": 7, "public_id": "item-7", "position_index": 0, "title": "Geländer",
                "required": true, "allow_not_present": true, "version": 1, "photos": [],
                "photo_requirements": ["no_defect": false, "not_present": false, "defect_info": false, "defect_urgent": false],
                "state": "no_defect"
            ] as [String: Any]]
            backend.inspectionDetails = try JSONSerialization.data(withJSONObject: ["items": [item], "unavailable_ids": []])
            let loaded = try await client.fetchSafetyInspection(id: job.id)
            #expect(loaded.suggestedDurationMinutes == suggestion)
            #expect(loaded.durationMinutes == nil)
            backend.connectionError = URLError(.notConnectedToInternet)
            let store = try #require(client.safetyInspectionStore)
            let cached = try #require(try store.cachedJob(job.id))
            var input = InspectionDurationInput()
            input.suggestedMinutes = cached.suggestedDurationMinutes
            #expect(input.minutes == suggestion)
            for invalid in [0, 1441] {
                #expect(throws: InspectionOfflineError.self) {
                    try store.complete(jobId: job.id, note: nil, durationMinutes: invalid)
                }
            }
            input.text = "38"
            let minutes = try #require(input.minutes)
            let completed = try await client.completeSafetyInspection(jobId: job.id, overallNote: nil, durationMinutes: minutes)
            #expect(completed.isTerminal)
            #expect(completed.durationMinutes == 38)
            #expect(completed.suggestedDurationMinutes == nil)
            #expect(try store.cachedJob(job.id)?.durationMinutes == 38)
        }
    }

    @Test func recreatingTheTestViewDoesNotResetTheServerData() async throws {
        try await withClient { client, backend in
            let first = try await client.fetchSafetyInspections(refresh: true)
            #expect(first.first?.object.address == "Prüfstand 1")

            _ = ListRefreshLayoutTestView()
            _ = ListRefreshLayoutTestView()

            let refreshed = try await client.fetchSafetyInspections(refresh: true)
            #expect(refreshed.first?.object.address == "Prüfstand 2")
            #expect(backend.inspectionRequests == 2)
        }
    }

    private func withClient(_ action: (APIClient, ListRefreshTestBackend) async throws -> Void) async throws {
        let backend = ListRefreshTestBackend.shared
        backend.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ListRefreshTestURLProtocol.self]
        let networkSession = URLSession(configuration: configuration)
        let baseURL = URL(string: "https://refresh-\(UUID().uuidString.lowercased()).example.invalid")!
        let store = SafetyInspectionOfflineStore()
        store.setActive(false)
        let client = APIClient(baseURL: baseURL, session: networkSession)
        client.accessToken = "test"
        client.safetyInspectionStore = store
        defer {
            store.stop()
            networkSession.invalidateAndCancel()
            backend.reset()
        }
        try store.bind(user: InspectionCategoryLayoutFixtures.user, baseURL: baseURL, token: "test", session: networkSession)
        try await action(client, backend)
    }
}
