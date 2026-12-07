import SwiftUI

struct CommissionFilterBarView: View {
    @Binding var ownerFilter: CommissionOwnerFilter
    @Binding var statusFilter: CommissionStatusFilter
    @Binding var sortMode: CommissionSortMode

    let users: [AppUser]
    let currentUserId: Int?
    let resultCount: Int
    @State private var activeFilter: FilterKind?
    @ScaledMetric(relativeTo: .subheadline) private var filterHeight: CGFloat = 44

    private enum FilterKind: String, Identifiable {
        case owner = "Zuständigkeit"
        case status = "Auftragsstatus"
        case sort = "Sortierung"
        var id: String { rawValue }
    }

    private var colleagueUsers: [AppUser] {
        users.filter { $0.id != currentUserId }.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    private var ownerFilterLabel: String {
        switch ownerFilter {
        case .mine: return "Meine"
        case .all: return "Alle"
        case .user(let userId): return users.first { $0.id == userId }?.displayName ?? "Kollege"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { activeFilter = .owner } label: { filterLabel(ownerFilterLabel) }
                    .accessibilityLabel("Zuständigkeit")
                    .accessibilityValue(ownerFilterLabel)
                Button { activeFilter = .status } label: { filterLabel(statusFilter.label) }
                    .accessibilityLabel("Auftragsstatus")
                    .accessibilityValue(statusFilter.label)
                Button { activeFilter = .sort } label: { filterLabel(sortMode.shortLabel) }
                    .accessibilityLabel("Sortierung")
                    .accessibilityValue(sortMode.label)
                    .accessibilityIdentifier("commissions.sort")
            }
            .font(.subheadline)
            .frame(height: filterHeight)
            .buttonStyle(.borderless)

            Text("\(resultCount) Aufträge")
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier("commissions.resultCount")
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
        .background(.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("commissions.filterHeader")
        .sheet(item: $activeFilter) { filter in
            NavigationStack {
                List {
                    switch filter {
                    case .owner:
                        choice("Meine", selected: ownerFilter == .mine) { ownerFilter = .mine }
                        ForEach(colleagueUsers) { user in
                            choice(user.displayName, selected: ownerFilter == .user(user.id)) { ownerFilter = .user(user.id) }
                        }
                        if !colleagueUsers.isEmpty {
                            choice("Alle", selected: ownerFilter == .all) { ownerFilter = .all }
                        }
                    case .status:
                        ForEach(CommissionStatusFilter.allCases) { item in
                            choice(item.label, selected: statusFilter == item) { statusFilter = item }
                        }
                    case .sort:
                        ForEach(CommissionSortMode.allCases) { mode in
                            choice(mode.label, selected: sortMode == mode) { sortMode = mode }
                        }
                    }
                }
                .navigationTitle(filter.rawValue)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Schließen") { activeFilter = nil }
                    }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private func filterLabel(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1).truncationMode(.tail)
            Image(systemName: "chevron.down").font(.caption2)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            activeFilter = nil
        } label: {
            HStack {
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityValue(selected ? "Ausgewählt" : "")
    }
}
