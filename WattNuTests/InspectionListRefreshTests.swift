import Foundation
import SwiftUI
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
            #expect(ordinary.allSatisfy { $0.blockTarget == nil })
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
            let groups = InspectionResultGroup.groups(for: loaded)
            #expect(groups.map(\.equipmentId) == [1, 2])
            #expect(groups.first?.sections.map(\.id) == [1, 9])
            let equipment = try #require(groups.first?.equipmentTarget)
            #expect(equipment.candidates.map(\.id) == [1, 2, 5, 7, 9])
            #expect(equipment.replacements.map(\.id) == [5])
            let section = try #require(sections.first)
            let target = try #require(section.blockTarget)
            #expect(target.candidates.map(\.id) == [1, 2, 7])
            #expect(target.requiresNotPresentNote == needsReason)
            if needsReason {
                #expect(throws: InspectionOfflineError.self) {
                    try store.markNotPresent(jobId: job.id, target: target, reason: "  ")
                }
                #expect(store.pendingCount == 0)
            }
            try store.markNotPresent(jobId: job.id, target: target, reason: needsReason ? " Grund " : "")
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
                try store.markNotPresent(jobId: job.id, target: target, reason: "Erneut")
            }
            #expect(throws: InspectionOfflineError.self) {
                try store.markNotPresent(jobId: job.id, target: equipment, reason: "Veraltet", confirmReplacement: true)
            }
            #expect(store.pendingCount == 3)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func offlineCompletionReturnsToTheRemainingInspectionsThenTheObjectList(playground: Bool, folders: Bool) async throws {
        try await withClient { client, backend in
            var jobs = try InspectionCategoryLayoutFixtures.navigationJobs()
            if playground {
                let place = jobs[0]
                jobs[0] = try InspectionCategoryLayoutFixtures.jobs()[0]
                for index in 1...2 {
                    jobs[index].object = place.object
                    jobs[index].playground = place.playground
                }
            } else {
                jobs[2].object = try JSONDecoder().decode(SafetyInspectionObjectSummary.self, from: Data("""
                {"level":"use_unit","erp_id":9,"building_erp_id":2,"economic_unit_erp_id":7,"has_coordinates":false}
                """.utf8))
            }
            jobs[1].results?[0].state = "defect_info"
            jobs[1].results?[0].note = "Befund"
            jobs[2].status = "in_progress"
            let items = try JSONSerialization.jsonObject(with: JSONEncoder().encode(jobs))
            backend.inspectionDetails = try JSONSerialization.data(withJSONObject: ["items": items, "unavailable_ids": []])
            for job in jobs {
                _ = try await client.fetchSafetyInspection(id: job.id)
            }
            backend.connectionError = URLError(.notConnectedToInternet)
            let store = try #require(client.safetyInspectionStore)
            let preferences = UserPreferencesStore()
            preferences.inspectionCategoriesAsFolders = folders
            preferences.inspectionStatusFilter = .all
            let navigation = AppNavigationStore(preferences: preferences)
            let listDepth = folders ? 1 : 0
            navigation.returnAfterCompletingInspection(jobs[1], in: store)
            #expect(navigation.inspectionCompletionNotice == nil)
            #expect(navigation.selectedTab == .commissions)

            let first = try await client.completeSafetyInspection(jobId: jobs[1].id, overallNote: nil, durationMinutes: 5)
            #expect(first.status == "completed_with_defects")
            navigation.returnAfterCompletingInspection(first, in: store)
            #expect(navigation.selectedTab == .safetyInspections)
            #expect(navigation.safetyInspectionPath.count == listDepth + 1)
            let notice = try #require(navigation.inspectionCompletionNotice)

            preferences.values.inspectionTemplateId = first.template.id
            navigation.returnAfterCompletingInspection(first, in: store)
            #expect(navigation.safetyInspectionPath.count == listDepth)
            preferences.values.inspectionTemplateId = nil

            let last = try await client.completeSafetyInspection(jobId: jobs[2].id, overallNote: nil, durationMinutes: 5)
            navigation.returnAfterCompletingInspection(last, in: store)
            #expect(navigation.safetyInspectionPath.count == listDepth)
            #expect(navigation.inspectionCompletionNotice != nil)
            #expect(navigation.inspectionCompletionNotice != notice)
        }
    }

    @Test func navigationUsesTheFilteredJobIdsAndGroupsOnlyTheSameEquipment() throws {
        let jobs = try InspectionCategoryLayoutFixtures.navigationJobs()
        let buildings = InspectionBuildingGroup.sortedByDistance(jobs) { _ in nil }
        #expect(buildings.count == 2)
        let multiple = try #require(buildings.first { $0.id.level == "building" })
        #expect(multiple.route(scope: "mine", userId: nil, initialStatus: "active").singleJobId == nil)
        #expect(Set(multiple.jobs.map(\.inspectionAreaId)).count == 1)
        let filtered = InspectionBuildingGroup.sortedByDistance(jobs.filter { $0.template.id == 2 }) { _ in nil }
        #expect(filtered.first?.route(scope: "mine", userId: nil, initialStatus: "active", templateId: 2).singleJobId == 2)
        let groups = InspectionResultGroup.groups(for: jobs[0])
        #expect(groups.count == 1)
        let equipment = try #require(groups.first)
        #expect(equipment.title == "A · Doppel-Schaukel")
        #expect(equipment.sections.map(\.blockKey) == ["block-1", "block-2", nil])
        #expect(equipment.sections.last?.equipmentHeading == nil)
        #expect(equipment.sections.first?.blockTarget?.requiresNotPresentNote == false)
        #expect(equipment.sections[1].blockTarget?.requiresNotPresentNote == true)
    }

    @Test(arguments: [true, false])
    func equipmentRequiresExplicitReplacementAndUsesOneReasonAcrossAllComponents(needsReason: Bool) async throws {
        try await withClient { client, backend in
            var job = try InspectionCategoryLayoutFixtures.playgroundJob()
            var results = try #require(job.results)
            results[1].requireNotPresentNote = needsReason
            for id in 4...10 {
                var row = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(results[2])) as? [String: Any])
                row["id"] = id
                row["public_id"] = "result-\(id)"
                row["position_index"] = id - 1
                row["note"] = NSNull()
                row["state"] = "not_checked"
                switch id {
                case 4: row["equipment_id"] = 11
                case 5: row["equipment_id"] = NSNull()
                case 6: row["allow_not_present"] = false
                case 7:
                    row["photo_requirements"] = ["no_defect": false, "not_present": true, "defect_info": false, "defect_urgent": false]
                case 8: row["excluded_reason"] = "Ausgenommen"
                case 9: row["state"] = "no_defect"
                default: row["state"] = "defect_urgent"
                }
                results.append(try JSONDecoder().decode(SafetyInspectionResult.self, from: JSONSerialization.data(withJSONObject: row)))
            }
            job.results = Array(results.reversed())
            let item = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job))
            backend.inspectionDetails = try JSONSerialization.data(withJSONObject: ["items": [item], "unavailable_ids": []])
            let loaded = try await client.fetchSafetyInspection(id: job.id)
            backend.connectionError = URLError(.notConnectedToInternet)
            let store = try #require(client.safetyInspectionStore)
            let groups = InspectionResultGroup.groups(for: loaded)
            #expect(groups.count == 3)
            #expect(groups.last?.equipmentTarget == nil)
            let target = try #require(groups.first?.equipmentTarget)
            #expect(target.candidates.map(\.id) == [1, 2, 3, 9, 10])
            #expect(target.replacements.map(\.id) == [3, 9, 10])
            #expect(target.requiresNotPresentNote == needsReason)
            #expect(throws: InspectionOfflineError.self) {
                try store.markNotPresent(jobId: job.id, target: target, reason: "Fehlt")
            }
            if needsReason {
                #expect(throws: InspectionOfflineError.self) {
                    try store.markNotPresent(jobId: job.id, target: target, reason: "  ", confirmReplacement: true)
                }
            }
            #expect(store.pendingCount == 0)
            try store.markNotPresent(
                jobId: job.id, target: target, reason: needsReason ? " Fehlt " : "", confirmReplacement: true
            )
            let updated = try #require(try store.cachedJob(job.id))
            let byId = try #require(updated.results).sorted { $0.id < $1.id }
            #expect(byId.filter { $0.state == "not_present" }.map(\.id) == [1, 2, 3, 9, 10])
            #expect(byId[2].note == (needsReason ? "Befund\nFehlt" : "Befund"))
            for index in [0, 1, 8, 9] {
                #expect(byId[index].note == (needsReason ? "Fehlt" : nil))
            }
            #expect(byId[3...7] == results[3...7])
            #expect(store.pendingCount == 5)
            #expect(InspectionResultGroup.groups(for: updated).first?.equipmentTarget?.canApply == false)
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
