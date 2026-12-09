import SwiftUI

struct InspectionNotPresentActionView: View {
    let resultId: Int
    let isAllowed: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Button(action: action) {
                Text(SafetyInspectionResultChoice.notPresent.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!isAllowed)
            .accessibilityIdentifier("inspection.notPresent.\(resultId)")
            if !isAllowed {
                Text("Von der Prüfvorlage nicht zugelassen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
