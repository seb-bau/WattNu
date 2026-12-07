#if DEBUG
import SwiftUI

struct MobileLayoutTestView: View {
    @State private var ownerFilter: CommissionOwnerFilter = .user(2)
    @State private var statusFilter: CommissionStatusFilter = .waitingForAcceptance
    @State private var sortMode: CommissionSortMode = .oldestFirst
    @State private var actionMessage = "Bereit"
    @State private var isMapPresented = false
    @State private var isFormPresented = false
    @State private var formTitle = ""

    private var actions: [ToolbarAction] {
        [
            ToolbarAction(id: "create", title: "Auftrag erfassen", systemImage: "plus") {
                formTitle = "Erfassung geöffnet"
                isFormPresented = true
            },
            ToolbarAction(id: "filter", title: "Filter anzeigen", systemImage: "line.3.horizontal.decrease.circle") {
                formTitle = "Filter geöffnet"
                isFormPresented = true
            },
            ToolbarAction(id: "search", title: "Suche anzeigen", systemImage: "magnifyingglass") { actionMessage = "Suche geöffnet" },
            ToolbarAction(id: "map", title: "Karte anzeigen", systemImage: "map") { isMapPresented = true },
            ToolbarAction(id: "reload", title: "Aktualisieren", systemImage: "arrow.clockwise") { actionMessage = "Aktualisiert" }
        ]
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
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarActionsMenu(title: "Auftragsaktionen", identifier: "layout.actions", actions: actions)
                }
            }
            .navigationDestination(isPresented: $isMapPresented) {
                Text("Karte geöffnet").navigationTitle("Karte")
            }
            .sheet(isPresented: $isFormPresented) {
                NavigationStack {
                    Text(formTitle)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Schließen") { isFormPresented = false }
                            }
                        }
                }
            }
        }
    }
}
#endif
