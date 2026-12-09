import SwiftUI

struct ToolbarAction: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let isEnabled: Bool
    let action: () -> Void

    init(id: String, title: String, systemImage: String, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.action = action
    }
}

struct ToolbarActions: ToolbarContent {
    let identifier: String
    let actions: [ToolbarAction]

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .automatic) {
            ForEach(actions) { item in
                Button(action: item.action) {
                    Label(item.title, systemImage: item.systemImage)
                }
                .disabled(!item.isEnabled)
                .accessibilityLabel(item.title)
                .accessibilityIdentifier("\(identifier).\(item.id)")
            }
        }
    }
}

struct ToolbarActionsMenu: View {
    let title: String
    let identifier: String
    let actions: [ToolbarAction]
    let showsTitle: Bool
    let systemImage: String
    @State private var isPresented = false
    @State private var selectedAction: ToolbarAction?

    init(title: String, identifier: String, actions: [ToolbarAction], showsTitle: Bool = false, systemImage: String = "ellipsis.circle") {
        self.title = title
        self.identifier = identifier
        self.actions = actions
        self.showsTitle = showsTitle
        self.systemImage = systemImage
    }

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Group {
                if showsTitle {
                    Label(title, systemImage: systemImage)
                } else {
                    Label(title, systemImage: systemImage).labelStyle(.iconOnly)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
        .sheet(isPresented: $isPresented, onDismiss: performSelection) {
            NavigationStack {
                List(actions) { item in
                    Button {
                        selectedAction = item
                        isPresented = false
                    } label: {
                        Label(item.title, systemImage: item.systemImage)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .disabled(!item.isEnabled)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(item.title)
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Schließen") { isPresented = false }
                    }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private func performSelection() {
        let action = selectedAction
        selectedAction = nil
        action?.action()
    }
}
