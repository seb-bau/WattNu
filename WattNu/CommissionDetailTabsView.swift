import SwiftUI

struct CommissionDetailTabsView: View {
    let tabOrder: CommissionDetailTabOrder?
    @Binding var selectedSection: CommissionDetailSection

    private var sections: [CommissionDetailSection] {
        tabOrder?.sections ?? CommissionDetailSection.allCases
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sections) { section in
                    Button(section.rawValue) {
                        selectedSection = section
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selectedSection == section ? Color.white : Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        selectedSection == section
                        ? Color.accentColor
                        : Color(.secondarySystemGroupedBackground)
                    )
                    .clipShape(Capsule())
                    .accessibilityIdentifier("commission-tab-\(section.configurationId)")
                    .accessibilityAddTraits(selectedSection == section ? .isSelected : [])
                }
            }
        }
        .padding()
    }
}
