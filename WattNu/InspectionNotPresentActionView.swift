import SwiftUI

struct InspectionNotPresentActionView: View {
    let resultId: Int
    let isAllowed: Bool
    let action: () -> Void

    var body: some View {
        if isAllowed {
            Button(action: action) {
                Text(SafetyInspectionResultChoice.notPresent.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("inspection.notPresent.\(resultId)")
        }
    }
}
