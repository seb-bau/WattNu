import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var session: SessionStore

    @State private var email = ""
    @State private var password = ""
    @State private var showSettings = false
    @State private var showScanner = false
    @State private var scannedCode: String?
    @FocusState private var isEmailFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                VStack(spacing: 8) {
                    Image(systemName: "checklist.checked")
                        .font(.system(size: 56))
                        .foregroundStyle(.blue)

                    Text("MachMa!")
                        .font(.largeTitle.bold())

                    Text("Auftrag rein. Haken dran. Feierabend!")
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 14) {
                    if session.isPasswordLoginAvailable {
                        TextField("E-Mail", text: $email)
                            .focused($isEmailFocused)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.emailAddress)
                            .autocorrectionDisabled()
                            .padding()
                            .background(.thinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 14))

                        SecureField("Kennwort", text: $password)
                            .textContentType(.password)
                            .padding()
                            .background(.thinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 14))

                        Button {
                            Task {
                                await session.login(email: email, password: password)
                            }
                        } label: {
                            if session.isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("Anmelden")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(email.isEmpty || password.isEmpty || session.isLoading)
                    }

                    if session.isMicrosoftLoginAvailable {
                        Button {
                            Task {
                                await session.loginWithMicrosoft()
                            }
                        } label: {
                            Text("Mit Microsoft anmelden")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(session.isLoading)
                    }

                    if !session.isPasswordLoginAvailable && !session.isMicrosoftLoginAvailable {
                        Text("Keine Anmeldeart verfügbar. Bitte Backend-Verbindung prüfen.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    if let message = session.mobileConfigErrorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)
                .disabled(session.isLoading)

                Spacer()

                VStack(spacing: 12) {
                    Button {
                        showSettings.toggle()
                    } label: {
                        Label("Verbindung einrichten", systemImage: "gearshape")
                    }
                    .foregroundStyle(.secondary)
                    .disabled(session.isLoading)

                    if let privacyURL = URL(
                        string: "https://www.mach-ma.app/datenschutz.html"
                    ) {
                        Link("Datenschutz", destination: privacyURL)
                            .font(.footnote)
                    }
                }
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isEmailFocused = false
                        scannedCode = nil
                        showScanner = true
                    } label: {
                        if session.isLoading {
                            ProgressView()
                                .accessibilityLabel("Anmeldung wird vorbereitet")
                        } else {
                            Label("Mit QR-Code einrichten", systemImage: "qrcode.viewfinder")
                                .labelStyle(.iconOnly)
                        }
                    }
                    .disabled(session.isLoading)
                    .accessibilityIdentifier("loginQRCodeButton")
                }
            }
            .task {
                await session.loadMobileConfig()
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    LocalConnectionSettingsView()
                }
            }
            .sheet(isPresented: $showScanner, onDismiss: configureFromScannedCode) {
                NavigationStack {
                    CodeScannerView(qrOnly: true) { code in
                        scannedCode = code
                        showScanner = false
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Anmeldung per QR-Code")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Abbrechen") {
                                scannedCode = nil
                                showScanner = false
                            }
                        }
                    }
                }
            }
        }
    }

    private func configureFromScannedCode() {
        guard let code = scannedCode else { return }
        scannedCode = nil

        do {
            let configuration = try LoginSetupConfiguration(code: code)
            Task {
                guard await session.configureLogin(using: configuration) else { return }
                email = ""
                password = ""
                switch configuration.loginType {
                case .microsoft:
                    await session.loginWithMicrosoft()
                case .password:
                    isEmailFocused = true
                }
            }
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
