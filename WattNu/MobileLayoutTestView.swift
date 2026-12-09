#if DEBUG
import SwiftUI

struct MobileLayoutTestView: View {
    @State private var ownerFilter: CommissionOwnerFilter = .user(2)
    @State private var statusFilter: CommissionStatusFilter = .waitingForAcceptance
    @State private var sortMode: CommissionSortMode = .oldestFirst
    @State private var actionMessage = "Bereit"
    @State private var isMapPresented = false
    @State private var activeForm: FormTarget?

    private enum FormTarget: String, Identifiable {
        case create = "Erfassung geöffnet"
        case filter = "Filter geöffnet"
        var id: String { rawValue }
    }

    private var actions: [ToolbarAction] {
        let primaryActions = [
            ToolbarAction(id: "create", title: "Auftrag erfassen", systemImage: "plus") {
                activeForm = .create
            },
            ToolbarAction(id: "filter", title: "Filter anzeigen", systemImage: "line.3.horizontal.decrease.circle") {
                activeForm = .filter
            },
            ToolbarAction(id: "search", title: "Suche anzeigen", systemImage: "magnifyingglass") { actionMessage = "Suche geöffnet" },
            ToolbarAction(id: "map", title: "Karte anzeigen", systemImage: "map") { isMapPresented = true }
        ]
        guard ProcessInfo.processInfo.arguments.contains("--overflow-actions") else { return primaryActions }
        return primaryActions + (1...16).map { index in
            ToolbarAction(id: "extra.\(index)", title: "Zusatzaktion \(index)", systemImage: "star") {
                actionMessage = "Zusatzaktion \(index) geöffnet"
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CommissionFilterBarView(
                    ownerFilter: $ownerFilter, statusFilter: $statusFilter, sortMode: $sortMode,
                    users: [AppUser(id: 2, email: "test@example.invalid", displayName: "Mitarbeiter mit sehr langem Namen", craftsmanErpId: 2, isAdmin: false, isForeman: false)],
                    currentUserId: 1, resultCount: 42
                )
                List {
                    Text(actionMessage).accessibilityIdentifier("layout.message")
                    HStack {
                        Text("Eigene freie Zeit")
                        Spacer()
                        FreeTimeActionsView(
                            edit: { actionMessage = "Bearbeitung geöffnet" },
                            delete: { actionMessage = "Löschung angefordert" }
                        )
                    }
                }
            }
            .navigationTitle("Aufträge und Prüfungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarActions(identifier: "layout.actions", actions: actions)
            }
            .navigationDestination(isPresented: $isMapPresented) {
                Text("Karte geöffnet").navigationTitle("Karte")
            }
            .sheet(item: $activeForm) { form in
                NavigationStack {
                    Text(form.rawValue)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Schließen") { activeForm = nil }
                            }
                        }
                }
            }
        }
    }
}
#endif
