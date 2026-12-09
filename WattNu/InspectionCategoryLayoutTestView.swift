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
    @State private var showsAction = true
    @State private var isAllowed = false
    @State private var selectionCount = 0

    var body: some View {
        Form {
            Toggle("Direkte Aktion anzeigen", isOn: $showsAction).accessibilityIdentifier("layout.showsNotPresent")
            Toggle("Ergebnis erlaubt", isOn: $isAllowed).accessibilityIdentifier("layout.allowsNotPresent")
            if showsAction {
                InspectionNotPresentActionView(resultId: 7, isAllowed: isAllowed) { selectionCount += 1 }
                    .buttonStyle(.bordered)
            }
            Text("Ausgewählt: \(selectionCount)").accessibilityIdentifier("layout.selectionCount")
        }
    }
}
#endif
