import SwiftUI
import UIKit

struct InspectionDisplayOptions: View {
    @ObservedObject private var preferences = UserPreferencesStore.shared

    var body: some View {
        Toggle("Prüfkategorien als Ordner anzeigen", isOn: $preferences.inspectionCategoriesAsFolders)
            .accessibilityIdentifier("inspection.categoryFolders")
        Toggle("Alle Prüfbausteine ausklappen", isOn: $preferences.expandAllInspectionBlocks)
            .accessibilityIdentifier("inspection.expandAllBlocks")
        Toggle("„Besuch / Wiedervorlage“ anzeigen", isOn: $preferences.showInspectionVisitActions)
            .accessibilityIdentifier("inspection.showVisitActions")
    }
}

struct AppSettingsView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var localSettings: LocalAppSettings
    @EnvironmentObject private var pushNotifications: PushNotificationManager
    @ObservedObject private var processInfos = ProcessInfoStore.shared
    @ObservedObject private var preferences = UserPreferencesStore.shared
    @ObservedObject private var categoryIcons = InspectionCategoryIconStore.shared
    @State private var isReloadingCategoryIcons = false
    @State private var categoryIconMessage: String?
    @State private var categoryIconError: String?
    @State private var isRefreshingBackendSettings = false
    @State private var isReadAllConfirmationPresented = false
    @State private var readAllMessage: String?
    @State private var readAllError: String?

    var body: some View {
        NavigationStack {
            Form {
                if let user = session.user {
                    Section("Angemeldet") {
                        DetailRowView(title: "Name", value: user.displayName)
                        DetailRowView(title: "E-Mail", value: user.email)
                        DetailRowView(title: "ERP-Handwerker-ID", value: user.craftsmanErpId.map(String.init) ?? "-")
                    }
                }

                Section {
                    DetailRowView(
                        title: "Systemberechtigung",
                        value: pushNotifications.authorizationStatusText
                    )

                    if pushNotifications.authorizationStatus == .notDetermined {
                        Button("Mitteilungen erlauben") {
                            Task {
                                await pushNotifications.requestAuthorization()
                            }
                        }
                    } else if pushNotifications.isDenied {
                        Button("Systemeinstellungen öffnen") {
                            pushNotifications.openSystemSettings()
                        }
                    }

                    if session.isPushPreferencesLoading && session.pushPreferences == nil {
                        ProgressView("Einstellungen werden geladen …")
                    } else {
                        ForEach(session.pushPreferences?.availableEvents ?? []) { event in
                            Toggle(
                                event.title,
                                isOn: pushPreferenceBinding(for: event)
                            )
                            .disabled(arePushPreferenceControlsDisabled)
                        }
                    }

                    if let message = session.pushRegistrationErrorMessage
                        ?? pushNotifications.registrationErrorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    DetailRowView(title: "Ungelesene Zusatzinfos", value: String(processInfos.unreadTotal))
                    Button("Alle Zusatzinfos als gelesen markieren") {
                        isReadAllConfirmationPresented = true
                    }
                    .disabled(processInfos.isMarkingAllRead)

                    if processInfos.isMarkingAllRead {
                        ProgressView("Lesestatus wird übertragen …")
                    }
                    if let readAllMessage {
                        Text(readAllMessage).font(.footnote)
                    }
                    if let readAllError {
                        Text(readAllError).font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text("Mitteilungen")
                } footer: {
                    Text("Diese Auswahl gilt für den Benutzer auf allen Geräten. Die Systemberechtigung wird auf jedem Gerät separat verwaltet.")
                }

                Section {
                    Toggle("Kalendereinladungen per E-Mail", isOn: Binding(
                        get: { session.appointmentPreferences?.calendarEmailEnabled ?? true },
                        set: { enabled in
                            Task { await session.updateAppointmentPreferences(enabled: enabled) }
                        }
                    ))
                    .disabled(session.appointmentPreferences == nil || session.isAppointmentPreferencesLoading || session.isAppointmentPreferencesSaving)

                    if session.isAppointmentPreferencesLoading || session.isAppointmentPreferencesSaving {
                        ProgressView("Einstellung wird übertragen …")
                    }
                    if let message = session.appointmentPreferencesErrorMessage {
                        Text(message).font(.footnote).foregroundStyle(.red)
                        Button("Erneut laden") {
                            Task { await session.loadAppointmentPreferences() }
                        }
                    }
                } header: {
                    Text("Termine")
                } footer: {
                    Text("Sie erhalten eine ICS-Einladung an Ihre E-Mail-Adresse, sobald ein Mieter einen Termin annimmt oder ein Termin eingetragen wird. Die Einstellung gilt auf allen Geräten.")
                }

                Section {
                    NavigationLink {
                        SynchronizationView()
                    } label: {
                        Label("Synchronisierung", systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                Section {
                    Picker("Weitere Aufträge am Objekt", selection: $preferences.relatedCommissionVisibility) {
                        ForEach(RelatedCommissionVisibility.allCases) { visibility in
                            Text(visibility.label).tag(visibility)
                        }
                    }
                } header: {
                    Text("Auftragsdetails")
                } footer: {
                    Text("Die Auswahl wird für Ihren Benutzer auf diesem Gerät gespeichert. Es werden nur aktive Aufträge angezeigt, auf die Sie Zugriff haben.")
                }

                Section {
                    InspectionDisplayOptions()
                    Button {
                        Task { await reloadCategoryIcons() }
                    } label: {
                        HStack {
                            if isReloadingCategoryIcons { ProgressView() }
                            Text("Kategorie-Symbole neu einlesen")
                        }
                    }
                    .disabled(isReloadingCategoryIcons || categoryIcons.isReloading || !session.isAuthenticated)
                    if let categoryIconMessage {
                        Text(categoryIconMessage).font(.footnote)
                    }
                    if let categoryIconError {
                        Text(categoryIconError).font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text("Prüfungen")
                } footer: {
                    Text("Die Auswahl gilt für Ihren Benutzer auf diesem Gerät. Über „Besuch / Wiedervorlage“ können Sie auch fehlenden Zugang melden. Kategorie-Symbole werden nur auf Wunsch neu eingelesen.")
                }

                Section("Darstellung") {
                    Picker("Design", selection: $localSettings.appearanceMode) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                }

                Section("Backend") {
                    DetailRowView(
                        title: "Backend-URL",
                        value: localSettings.baseURLString
                    )

                    Button {
                        guard !isRefreshingBackendSettings else {
                            return
                        }

                        isRefreshingBackendSettings = true

                        Task {
                            defer {
                                isRefreshingBackendSettings = false
                            }

                            await session.loadMobileConfig()
                            await session.loadPushPreferences()
                            await session.loadAppointmentPreferences()
                            await synchronizePushDevice()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if isRefreshingBackendSettings {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }

                            Text(
                                isRefreshingBackendSettings
                                    ? "Wird aktualisiert …"
                                    : "Backend-Einstellungen aktualisieren"
                            )
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isRefreshingBackendSettings)

                    if let message = session.mobileConfigErrorMessage {
                        Text(message)
                            .foregroundStyle(.red)
                    }
                }

                Section("Anmeldung") {
                    DetailRowView(
                        title: "Kennwort",
                        value: session.isPasswordLoginAvailable ? "Verfügbar" : "Nicht verfügbar"
                    )

                    DetailRowView(
                        title: "Microsoft",
                        value: session.isMicrosoftLoginAvailable ? "Verfügbar" : "Nicht verfügbar"
                    )
                }
                
                Section("Rechtliches") {
                    if let privacyURL = URL(
                        string: "https://www.mach-ma.app/datenschutz.html"
                    ) {
                        Link(destination: privacyURL) {
                            Label("Datenschutz", systemImage: "hand.raised")
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task {
                            await session.logout(
                                installationId: pushNotifications.installationId
                            )
                        }
                    } label: {
                        Text("Abmelden")
                    }
                } footer: {
                    Text(installedVersion)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .navigationTitle("Einstellungen")
            .confirmationDialog("Alle Zusatzinfos als gelesen markieren?", isPresented: $isReadAllConfirmationPresented, titleVisibility: .visible) {
                Button("Als gelesen markieren", role: .destructive) {
                    Task { await markAllProcessInfosRead() }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Alle bisherigen Zusatzinfos zu Ihren Aufträgen gelten anschließend auf allen Geräten als gelesen. Neue Zusatzinfos werden weiterhin angezeigt. Eine Verbindung zum Server ist erforderlich.")
            }
            .task {
                await session.loadPushPreferences()
                await session.loadAppointmentPreferences()
                await processInfos.refresh(apiClient: session.apiClient)
            }
        }
    }

    private func reloadCategoryIcons() async {
        guard !isReloadingCategoryIcons else { return }
        isReloadingCategoryIcons = true
        categoryIconMessage = nil
        categoryIconError = nil
        defer { isReloadingCategoryIcons = false }
        do {
            try await categoryIcons.reload(apiClient: session.apiClient)
            categoryIconMessage = "Die Kategorie-Symbole wurden neu eingelesen."
        } catch {
            if !error.isRequestCancellation { categoryIconError = error.localizedDescription }
        }
    }

    private func markAllProcessInfosRead() async {
        readAllMessage = nil
        readAllError = nil
        do {
            let response = try await processInfos.markAllRead(apiClient: session.apiClient)
            readAllMessage = response.summary.total == 0
                ? "Alle bisherigen Zusatzinfos wurden als gelesen markiert."
                : "Der Lesestatus wurde gespeichert. Inzwischen sind weitere Zusatzinfos eingegangen."
            do {
                try session.commissionStore.applyReadConfirmations(response.readItems)
            } catch {
                readAllError = "Der Lesestatus ist auf dem Server gespeichert. Der lokale Stand konnte nicht aktualisiert werden: \(error.localizedDescription)"
            }
        } catch {
            if !error.isRequestCancellation {
                readAllError = "Der Lesestatus konnte nicht zurückgesetzt werden. Bitte mit einer Verbindung zum Server erneut versuchen. \(error.localizedDescription)"
            }
        }
    }

    private var installedVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "MachMa! · Version \(version) (Build \(build))"
    }
    
    private func pushPreferenceBinding(
        for event: AppPushEvent
    ) -> Binding<Bool> {
        Binding(
            get: {
                session.pushPreferences?.isEnabled(event) ?? false
            },
            set: { enabled in
                Task {
                    await session.updatePushPreferences(
                        event: event,
                        enabled: enabled
                    )
                }
            }
        )
    }

    private var arePushPreferenceControlsDisabled: Bool {
        session.isPushPreferencesSaving
        || session.isPushPreferencesLoading
        || session.pushPreferences == nil
    }

    private func synchronizePushDevice() async {
        let appVersion = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String

        await session.synchronizePushDevice(
            deviceToken: pushNotifications.deviceToken,
            notificationsDenied: pushNotifications.isDenied,
            installationId: pushNotifications.installationId,
            appVersion: appVersion,
            deviceName: UIDevice.current.model
        )
    }
}

