import SwiftUI

struct CommissionFilterBarView: View {
    @Binding var ownerFilter: CommissionOwnerFilter
    @Binding var statusFilter: CommissionStatusFilter
    @Binding var sortMode: CommissionSortMode

    let users: [AppUser]
    let currentUserId: Int?
    let resultCount: Int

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
                Menu {
                    Picker("Zuständigkeit", selection: $ownerFilter) {
                        Text("Meine").tag(CommissionOwnerFilter.mine)
                        ForEach(colleagueUsers) { user in
                            Text(user.displayName).tag(CommissionOwnerFilter.user(user.id))
                        }
                        if !colleagueUsers.isEmpty {
                            Text("Alle").tag(CommissionOwnerFilter.all)
                        }
                    }
                } label: {
                    filterLabel(ownerFilterLabel)
                }
                .accessibilityLabel("Zuständigkeit")
                .accessibilityValue(ownerFilterLabel)

                Menu {
                    Picker("Auftragsstatus", selection: $statusFilter) {
                        ForEach(CommissionStatusFilter.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                } label: {
                    filterLabel(statusFilter.label)
                }
                .accessibilityLabel("Auftragsstatus")
                .accessibilityValue(statusFilter.label)

                Menu {
                    Picker("Sortierung", selection: $sortMode) {
                        ForEach(CommissionSortMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                } label: {
                    filterLabel(sortMode.shortLabel)
                }
                .accessibilityLabel("Sortierung")
                .accessibilityValue(sortMode.label)
                .accessibilityIdentifier("commissions.sort")
            }
            .font(.subheadline)
            .buttonStyle(.borderless)

            Text("\(resultCount) Aufträge")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
        .background(.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("commissions.filterHeader")
    }

    private func filterLabel(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
            Image(systemName: "chevron.down")
                .font(.caption2)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}
