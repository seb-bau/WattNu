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

    @Test func ordinaryInspectionCanFinishOfflineWithoutANotPresentNote() async throws {
        try await withClient { client, backend in
            let job = try InspectionCategoryLayoutFixtures.jobs()[0]
            let data = try JSONEncoder().encode(job)
            var item = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            item["results"] = [[
                "id": 7, "public_id": "item-7", "position_index": 0, "title": "Prüfpunkt",
                "required": true, "allow_not_present": true, "require_not_present_note": false,
                "photo_requirements": ["no_defect": false, "not_present": false, "defect_info": false, "defect_urgent": false],
                "state": "not_checked", "version": 1, "photos": []
            ] as [String: Any]]
            backend.inspectionDetails = try JSONSerialization.data(withJSONObject: ["items": [item], "unavailable_ids": []])
            let loaded = try await client.fetchSafetyInspection(id: job.id)
            #expect(loaded.playground == nil)
            backend.connectionError = URLError(.notConnectedToInternet)
            let store = try #require(client.safetyInspectionStore)
            let updated = try store.saveResult(
                jobId: job.id, resultId: 7, state: "not_present", note: nil, immediateAction: nil, version: 1
            )
            #expect(updated.note == nil)
            #expect(updated.completionIssues.isEmpty)
            let completed = try await client.completeSafetyInspection(jobId: job.id, overallNote: nil, durationMinutes: 10)
            #expect(completed.isTerminal)
        }
    }

    @Test(arguments: [true, false])
    func sharedBlockKeepsEquipmentAndOrdinarySectionsSeparateOffline(needsReason: Bool) async throws {
        try await withClient { client, backend in
            var job = try InspectionCategoryLayoutFixtures.jobs()[0]
            job.results = try (1...9).map { id in
                let payload: [String: Any] = [
                    "id": id, "public_id": "result-\(id)", "position_index": id,
                    "title": "Punkt \(id)", "section_key": id <= 2 ? "a" : "b",
                    "equipment_id": id == 8 ? 2 : 1, "equipment_label": "Typ",
                    "required": true, "allow_not_present": id != 3, "version": 1, "photos": [],
                    "require_not_present_note": id == 1 ? false : (id == 2 || id == 7 ? needsReason : true),
                    "photo_requirements": ["no_defect": false, "not_present": id == 4, "defect_info": false, "defect_urgent": false],
                    "state": id == 5 ? "defect_info" : "not_checked"
                ]
                let data = try JSONSerialization.data(withJSONObject: payload)
                var result = try JSONDecoder().decode(SafetyInspectionResult.self, from: data)
                if id != 9 {
                    result.playgroundBlock = PlaygroundInspectionBlock(key: "shared", title: "Vorlage", heading: id > 2 ? "Teil" : nil)
                }
                if id == 5 { result.note = "Befund" }
                if id == 6 { result.excludedReason = "Ausgenommen" }
                if id == 7 { result.note = "Hinweis" }
                return result
            }
            let ordinary = InspectionResultSection.sections(for: job)
            #expect(ordinary.map(\.results.count) == [2, 7])
            #expect(ordinary.allSatisfy { $0.notPresentCandidates.isEmpty })
            job.playground = try JSONDecoder().decode(PlaygroundInspectionSummary.self, from: Data("""
            {"id":1,"name":"Platz","scope_version":1,"inspection_kind":"operational",
             "inspection_kind_label":"Prüfart","has_pending_supplements":false,"supplements":[]}
            """.utf8))
            let item = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job))
            backend.inspectionDetails = try JSONSerialization.data(withJSONObject: ["items": [item], "unavailable_ids": []])
            let loaded = try await client.fetchSafetyInspection(id: job.id)
            #expect(loaded.playground?.inspectionKindLabel == "Prüfart")
            backend.connectionError = URLError(.notConnectedToInternet)
            let store = try #require(client.safetyInspectionStore)
            let sections = InspectionResultSection.sections(for: loaded)
            #expect(sections.map(\.results.count) == [7, 1, 1])
            let section = try #require(sections.first)
            #expect(section.notPresentCandidates.map(\.id) == [1, 2, 7])
            #expect(section.requiresNotPresentNote == needsReason)
            if needsReason {
                #expect(throws: InspectionOfflineError.self) {
                    try store.markBlockNotPresent(jobId: job.id, section: section, reason: "  ")
                }
                #expect(store.pendingCount == 0)
            }
            try store.markBlockNotPresent(jobId: job.id, section: section, reason: needsReason ? " Grund " : "")
            let cached = try #require(try store.cachedJob(job.id))
            let results = try #require(cached.results)
            #expect(results.filter { $0.state == "not_present" }.map(\.id) == [1, 2, 7])
            #expect(results[0].note == nil)
            #expect(results[1].note == (needsReason ? "Grund" : nil))
            #expect(results[4].state == "defect_info")
            #expect(results[4].note == "Befund")
            #expect(results[6].note == (needsReason ? "Hinweis\nGrund" : "Hinweis"))
            #expect(InspectionResultSection.sections(for: cached).first?.remainingCount == 2)
            #expect(throws: InspectionOfflineError.self) {
                try store.markBlockNotPresent(jobId: job.id, section: section, reason: "Erneut")
            }
            #expect(store.pendingCount == 3)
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
