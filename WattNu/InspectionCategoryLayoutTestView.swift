#if DEBUG
import SwiftUI

enum InspectionCategoryLayoutFixtures {
    static let user = AppUser(id: 1, email: "test@example.invalid", displayName: "Prüfer", craftsmanErpId: 1, isAdmin: false, isForeman: false)

    static func jobs() throws -> [SafetyInspectionJob] {
        try [(1, "Spielplätze", "Spielplatzweg 1"), (2, "Pumpen", "Pumpenweg 2")].map { id, name, address in
            let payload: [String: Any] = [
                "id": id, "public_id": "job-\(id)", "status": "planned", "period_key": "test-\(id)",
                "period_start": "2026-12-01", "period_end": "2026-12-31", "due_from": "2026-12-01", "due_to": "2026-12-31",
                "warning_on": "2026-12-20", "missed_on": "2027-01-01", "is_due": true, "is_overdue": false,
                "is_terminal": false, "can_edit": true, "group": ["id": id, "name": name],
                "template": ["id": id, "name": "Prüfplan \(name)", "version": 1, "category": ["id": id, "name": name]],
                "assigned_user": ["id": 1, "email": "test@example.invalid", "display_name": "Prüfer", "is_admin": false, "is_foreman": false],
                "object": ["level": "building", "erp_id": id, "building_erp_id": id, "economic_unit_erp_id": 7, "has_coordinates": true, "address": address, "latitude": 51.61 + Double(id) * 0.001, "longitude": 7.52],
                "progress": ["result_count": 1, "checked_count": 0, "defect_count": 0, "photo_count": 0],
            ]
            return try JSONDecoder().decode(SafetyInspectionJob.self, from: JSONSerialization.data(withJSONObject: payload))
        }
    }

    static func playgroundJob() throws -> SafetyInspectionJob {
        var job = try jobs()[0]
        job.object = try JSONDecoder().decode(SafetyInspectionObjectSummary.self, from: Data("""
        {"level":"playground","local_id":1,"economic_unit_erp_id":7,"has_coordinates":false,"location":"Spielplatz Nord"}
        """.utf8))
        job.playground = try JSONDecoder().decode(PlaygroundInspectionSummary.self, from: Data("""
        {"id":1,"name":"Spielplatz Nord","scope_version":1,"has_pending_supplements":false,"supplements":[]}
        """.utf8))
        job.progress = SafetyInspectionProgress(resultCount: 3, checkedCount: 1, defectCount: 1, photoCount: 0)
        job.results = try (1...3).map { id in
            let label = "A · Doppel-Schaukel"
            var row: [String: Any] = [
                "id": id, "public_id": "result-\(id)", "position_index": id - 1,
                "title": "Kontrolle \(id)", "section_key": "part-\(id)", "section_title": label,
                "equipment_id": 10, "equipment_label": label, "required": true,
                "allow_not_present": true, "require_not_present_note": id == 2,
                "photo_requirements": ["no_defect": false, "not_present": false, "defect_info": false, "defect_urgent": false],
                "state": id == 3 ? "defect_info" : "not_checked", "version": 1, "photos": []
            ]
            if id == 3 {
                row["note"] = "Befund"
            } else {
                row["playground_block"] = ["key": "block-\(id)", "title": id == 1 ? "Bestandteile aus Holz" : "Bestandteile aus Stahl"]
            }
            return try JSONDecoder().decode(SafetyInspectionResult.self, from: JSONSerialization.data(withJSONObject: row))
        }
        return job
    }

    static func navigationJobs() throws -> [SafetyInspectionJob] {
        let building = try jobs()[1]
        var third = try JSONSerialization.jsonObject(with: JSONEncoder().encode(building)) as! [String: Any]
        third["id"] = 3
        third["public_id"] = "job-3"
        third["template"] = ["id": 3, "name": "Zweite Kontrolle", "version": 1, "category": ["id": 2, "name": "Pumpen"]]
        let other = try JSONDecoder().decode(SafetyInspectionJob.self, from: JSONSerialization.data(withJSONObject: third))
        var playground = try playgroundJob()
        playground.suggestedDurationMinutes = 5
        let ready = try [building, other].map { value in
            var job = value
            job.suggestedDurationMinutes = 5
            job.progress = SafetyInspectionProgress(resultCount: 1, checkedCount: 1, defectCount: 0, photoCount: 0)
            job.results = try JSONDecoder().decode([SafetyInspectionResult].self, from: Data("""
            [{"id":\(job.id + 10),"public_id":"result-\(job.id + 10)","position_index":0,"title":"Kontrolle",
              "required":true,"allow_not_present":true,"version":1,"photos":[],"state":"no_defect",
              "photo_requirements":{"no_defect":false,"not_present":false,"defect_info":false,"defect_urgent":false}}]
            """.utf8))
            return job
        }
        return [playground] + ready
    }
}

struct InspectionCategoryLayoutTestView: View {
    @StateObject private var session = SessionStore()
    @StateObject private var navigation = AppNavigationStore()
    @StateObject private var location = LocationStore()
    @ObservedObject private var preferences = UserPreferencesStore.shared
    @State private var isPrepared = false

    var body: some View {
        Group {
            if isPrepared {
                inspectionList
            } else {
                ProgressView("Testansicht wird vorbereitet …")
            }
        }
        .task {
            guard !isPrepared else { return }
            session.user = InspectionCategoryLayoutFixtures.user
            preferences.values = SavedUserPreferences()
            preferences.inspectionCategoriesAsFolders = true
            isPrepared = true
        }
    }

    private var inspectionList: some View {
        SafetyInspectionListView(initialJobs: try! InspectionCategoryLayoutFixtures.jobs(), loadsRemoteData: false)
            .environmentObject(session)
            .environmentObject(session.inspectionStore)
            .environmentObject(navigation)
            .environmentObject(location)
            .safeAreaInset(edge: .bottom) {
                Toggle("Prüfkategorien als Ordner anzeigen", isOn: $preferences.inspectionCategoriesAsFolders)
                    .accessibilityIdentifier("layout.categoryFolders")
                    .padding()
                    .background(.bar)
            }
    }
}

struct InspectionNotPresentLayoutTestView: View {
    @State private var isAllowed = false
    @State private var selectionCount = 0

    var body: some View {
        Form {
            Toggle("Ergebnis erlaubt", isOn: $isAllowed).accessibilityIdentifier("layout.allowsNotPresent")
            InspectionNotPresentActionView(resultId: 7, isAllowed: isAllowed) { selectionCount += 1 }
                .buttonStyle(.bordered)
            Text("Ausgewählt: \(selectionCount)").accessibilityIdentifier("layout.selectionCount")
        }
    }
}
#endif
