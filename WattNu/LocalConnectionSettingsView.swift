import SwiftUI

struct LocalConnectionSettingsView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var server = ""
    @State private var isLoadingBackendSettings = false

    var body: some View {
        let address = BackendAddress(server)
        let isCurrentServer = address?.url == session.localSettings.baseURL

        Form {
            Section("Backend") {
                TextField("Servername oder Backend-URL", text: $server)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .disabled(isLoadingBackendSettings)

                if address == nil && !server.isEmpty {
                    Text(APIError.invalidBaseURL.localizedDescription)
                        .foregroundStyle(.red)
                } else {
                    Text("Der Servername genügt. WattNu verwendet immer HTTPS.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button {
                    if let address { loadSettings(for: address) }
                } label: {
                    HStack(spacing: 10) {
                        if isLoadingBackendSettings {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.down.circle")
                        }

                        Text(
                            isLoadingBackendSettings
                                ? "Wird geladen …"
                                : "Backend-Einstellungen laden"
                        )
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isLoadingBackendSettings || address == nil)
            }

            Section("Anmeldung") {
                if isCurrentServer, let message = session.mobileConfigErrorMessage {
                    Text(message)
                        .foregroundStyle(.red)
                } else if isCurrentServer && session.mobileConfig != nil {
                    Label(
                        session.isPasswordLoginAvailable ? "Kennwort-Anmeldung verfügbar" : "Kennwort-Anmeldung nicht verfügbar",
                        systemImage: session.isPasswordLoginAvailable ? "checkmark.circle" : "xmark.circle"
                    )

                    Label(
                        session.isMicrosoftLoginAvailable ? "Microsoft-Anmeldung verfügbar" : "Microsoft-Anmeldung nicht verfügbar",
                        systemImage: session.isMicrosoftLoginAvailable ? "checkmark.circle" : "xmark.circle"
                    )
                } else if !isLoadingBackendSettings {
                    Text("Backend-Einstellungen noch nicht geladen.")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Fertig") {
                    guard let address else { return }
                    loadSettings(for: address)
                    dismiss()
                }
                .disabled(isLoadingBackendSettings || address == nil)
            }
        }
        .navigationTitle("Verbindung")
        .onAppear {
            server = session.localSettings.baseURLString
        }
    }

    private func loadSettings(for address: BackendAddress) {
        guard !isLoadingBackendSettings else { return }
        server = address.url.absoluteString
        session.localSettings.backendAddress = address
        session.applyCurrentBaseURL()
        isLoadingBackendSettings = true
        Task {
            defer { isLoadingBackendSettings = false }
            await session.loadMobileConfig()
        }
    }
}
