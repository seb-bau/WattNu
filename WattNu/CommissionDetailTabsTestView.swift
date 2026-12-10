#if DEBUG
import SwiftUI

struct CommissionDetailTabsTestView: View {
    @State private var tabOrder: CommissionDetailTabOrder?
    @State private var selectedSection: CommissionDetailSection = .order

    var body: some View {
        NavigationStack {
            VStack {
                CommissionDetailTabsView(tabOrder: tabOrder, selectedSection: $selectedSection)
                Text("Ausgewählt: \(selectedSection.rawValue)")
                    .accessibilityIdentifier("commission-tabs.selection")
                Button("Backend-Reihenfolge laden") {
                    tabOrder = CommissionDetailTabOrder(identifiers: ["history", "infos", "order", "materials", "time", "photos"])
                }
                Button("Standardreihenfolge laden") {
                    tabOrder = nil
                }
                Spacer()
            }
            .navigationTitle("Auftrag")
        }
    }
}
#endif
