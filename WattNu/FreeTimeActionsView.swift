import SwiftUI

struct FreeTimeActionsView: View {
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: edit) {
                Image(systemName: "pencil")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Freie Zeit bearbeiten")
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Freie Zeit löschen")
        }
        .buttonStyle(.borderless)
    }
}
