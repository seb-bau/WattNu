#if DEBUG
import SwiftUI

struct MobileLayoutTestView: View {
    @State private var ownerFilter: CommissionOwnerFilter = .user(2)
    @State private var statusFilter: CommissionStatusFilter = .waitingForAcceptance
    @State private var sortMode: CommissionSortMode = .oldestFirst
    @State private var actionMessage = "Bereit"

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
                    ToolbarActionsMenu(title: "Auftragsaktionen", identifier: "layout.actions") {
                        Button("Auftrag erfassen", systemImage: "plus") { actionMessage = "Erfassung geöffnet" }
                        Button("Filter anzeigen", systemImage: "line.3.horizontal.decrease.circle") { actionMessage = "Filter geöffnet" }
                        Button("Suche anzeigen", systemImage: "magnifyingglass") { actionMessage = "Suche geöffnet" }
                        NavigationLink {
                            Text("Karte geöffnet").navigationTitle("Karte")
                        } label: {
                            Label("Karte anzeigen", systemImage: "map")
                        }
                        Button("Aktualisieren", systemImage: "arrow.clockwise") { actionMessage = "Aktualisiert" }
                    }
                }
            }
        }
    }
}
#endif
