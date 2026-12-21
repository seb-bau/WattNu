import Foundation
import Testing
@testable import WattNu

@MainActor
struct PlaygroundInspectionTests {
    private func object(level: String, localId: Int? = nil, erpId: Int? = nil) throws -> SafetyInspectionObjectSummary {
        var fields: [String: Any] = [
            "level": level, "economic_unit_erp_id": 7, "has_coordinates": false,
            "building_erp_id": 42
        ]
        fields["local_id"] = localId
        fields["erp_id"] = erpId
        return try JSONDecoder().decode(SafetyInspectionObjectSummary.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    @Test func playgroundsKeepTheirOwnIdentityEvenAtTheSameBuilding() throws {
        let first = try object(level: "playground", localId: 1)
        let second = try object(level: "playground", localId: 2)
        #expect(first.erpId == nil)
        #expect(first.identityId == 1)
        #expect(first.levelLabel == "Spielplatz")
        #expect(InspectionBuildingId(first) != InspectionBuildingId(second))
        #expect(InspectionBuildingId(first).level == "playground")
    }

    @Test func existingObjectsStillUseTheirErpIdentity() throws {
        let existing = try object(level: "building", erpId: 42)
        #expect(existing.localId == nil)
        #expect(existing.identityId == 42)
        #expect(InspectionBuildingId(existing).objectId == 42)
    }

    @Test func scopeAndSupplementReferencesSurviveOfflineCoding() throws {
        let data = Data("""
        {"id":1,"name":"Testspielplatz","scope_version":3,"parent_job_id":12,
         "inspection_kind":"visual","has_pending_supplements":true,
         "requirements_notice":"Prüfvorgaben geändert",
         "replacement_job_id":18,"replaces_job_ids":[8,9],
         "supplements":[{"id":15,"status":"planned","due_to":"2026-12-10"}]}
        """.utf8)
        let scope = try JSONDecoder().decode(PlaygroundInspectionSummary.self, from: data)
        let restored = try JSONDecoder().decode(PlaygroundInspectionSummary.self, from: JSONEncoder().encode(scope))
        #expect(restored == scope)
        #expect(restored.parentJobId == 12)
        #expect(restored.replacementJobId == 18)
        #expect(restored.requirementsNotice == "Prüfvorgaben geändert")
        #expect(restored.replacesJobIds == [8, 9])
        #expect(restored.hasPendingSupplements)
        #expect(restored.supplements.map(\.id) == [15])
        var legacyPayload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacyPayload.removeValue(forKey: "requirements_notice")
        legacyPayload.removeValue(forKey: "replacement_job_id")
        legacyPayload.removeValue(forKey: "replaces_job_ids")
        let legacy = try JSONDecoder().decode(PlaygroundInspectionSummary.self, from: JSONSerialization.data(withJSONObject: legacyPayload))
        #expect(legacy.requirementsNotice == nil)
        #expect(legacy.replacementJobId == nil)
        #expect(legacy.replacesJobIds == nil)
    }

    @Test func durationSuggestionTracksRefreshesUntilTheUserEditsOrClearsIt() {
        var input = InspectionDurationInput()
        #expect(input.text.isEmpty)
        #expect(input.minutes == nil)
        input.suggestedMinutes = 35
        #expect(input.text == "35")
        input.suggestedMinutes = 45
        #expect(input.minutes == 45)
        input.text = "38"
        input.suggestedMinutes = 50
        #expect(input.minutes == 38)
        input.text = ""
        input.suggestedMinutes = 35
        #expect(input.text.isEmpty)
        #expect(input.minutes == nil)
    }

    @Test func durationRequiresWholeMinutesWithOrWithoutASuggestion() {
        var input = InspectionDurationInput()
        for value in ["", " ", "0", "-1", "1.5", "2,5", "1441", "neun"] {
            input.text = value
            #expect(input.minutes == nil)
        }
        input.text = " 1 "
        #expect(input.minutes == 1)
        input.text = "1440"
        #expect(input.minutes == 1440)
    }

    @Test func offlineCompletionCarriesTheInspectedScopeVersion() throws {
        let request = InspectionOperationRequest(kind: "complete", jobId: 7, scopeVersion: 3, durationMinutes: 73)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any]
        #expect(encoded?["scope_version"] as? Int == 3)
        #expect(encoded?["duration_minutes"] as? Int == 73)
        let restored = try JSONDecoder().decode(InspectionOperationRequest.self, from: JSONEncoder().encode(request))
        #expect(restored.scopeVersion == 3)
        #expect(restored.durationMinutes == 73)
        let legacy = try JSONDecoder().decode(InspectionOperationRequest.self, from: Data("""
        {"operation_id":"test","kind":"complete","job_id":7,"occurred_at":"2026-12-04T10:00:00Z"}
        """.utf8))
        #expect(legacy.scopeVersion == nil)
        #expect(legacy.durationMinutes == nil)
    }

    @Test func inspectionCategoriesAndDurationPolicySurviveOfflineCodingAndLegacyCaches() throws {
        let data = Data("""
        {"id":7,"name":"Spielplatzkontrolle","version":2,
         "requires_duration":true,"category":{"id":4,"name":"Spielplatz"}}
        """.utf8)
        let template = try JSONDecoder().decode(SafetyInspectionTemplateSummary.self, from: data)
        let restored = try JSONDecoder().decode(SafetyInspectionTemplateSummary.self, from: JSONEncoder().encode(template))
        #expect(restored == template)
        #expect(restored.requiresDuration == true)
        #expect(restored.category?.name == "Spielplatz")
        let legacy = try JSONDecoder().decode(SafetyInspectionTemplateSummary.self, from: Data("""
        {"id":7,"name":"Bestandsplan","version":1}
        """.utf8))
        #expect(legacy.requiresDuration == nil)
        #expect(legacy.category == nil)
        let request = SafetyInspectionCompletionRequest(overallNote: nil, durationMinutes: 73)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any]
        #expect(encoded?["duration_minutes"] as? Int == 73)
    }

    @Test func notPresentPolicySurvivesOfflineCodingAndControlsChoicesAndCompletion() throws {
        for allowed in [true, false] {
            let data = Data("""
            {"id":7,"public_id":"item-7","position_index":0,"title":"Geländer",
             "required":true,"allow_not_present":\(allowed),"version":1,"photos":[],
             "photo_requirements":{"no_defect":false,"not_present":false,"defect_info":false,"defect_urgent":false},
             "state":"not_present","note":"Kein Geländer am Eingang"}
            """.utf8)
            let result = try JSONDecoder().decode(SafetyInspectionResult.self, from: data)
            var cached = try JSONDecoder().decode(SafetyInspectionResult.self, from: JSONEncoder().encode(result))
            let choices = SafetyInspectionResultChoice.available(for: cached)
            #expect(choices.contains(.notPresent) == allowed)
            #expect(choices.contains(.noDefect))
            #expect(choices.contains(.urgentDefect))
            #expect(cached.completionIssues.isEmpty == allowed)
            #expect(cached.requiresNote(for: "not_present"))
            #expect(!cached.missingRequirements(for: "not_present", note: nil).isEmpty)
            #expect(cached.missingRequirements(for: "no_defect", note: nil).isEmpty)
            cached.excludedReason = "Gerätebestand geändert"
            #expect(cached.completionIssues.isEmpty)
        }
    }

    @Test(arguments: [true, false])
    func optionalNotPresentNoteKeepsPhotoAndDefectRequirements(requiresPhoto: Bool) throws {
        let data = Data("""
        {"id":7,"public_id":"item-7","position_index":0,"title":"Prüfpunkt",
         "required":true,"allow_not_present":true,"require_not_present_note":false,"version":1,"photos":[],
         "photo_requirements":{"no_defect":false,"not_present":\(requiresPhoto),"defect_info":false,"defect_urgent":false},
         "state":"not_present"}
        """.utf8)
        let result = try JSONDecoder().decode(SafetyInspectionResult.self, from: data)
        let cached = try JSONDecoder().decode(SafetyInspectionResult.self, from: JSONEncoder().encode(result))
        #expect(!cached.requiresNote(for: "not_present"))
        #expect(cached.completionIssues == (requiresPhoto ? ["Pflichtfoto fehlt."] : []))
        #expect(cached.requiresNote(for: "defect_info"))
        #expect(cached.requiresNote(for: "defect_urgent"))
    }

    @Test func urgentDefectsAreAnExplicitChoice() {
        #expect(SafetyInspectionResultChoice.allCases.contains(.urgentDefect))
        #expect(SafetyInspectionResultChoice.urgentDefect.rawValue == "defect_urgent")
        #expect(SafetyInspectionResultChoice.urgentDefect.label == "Dringender Mangel")
    }
}
