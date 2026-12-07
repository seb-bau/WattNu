import SwiftUI

struct MyTimeView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var inspections: SafetyInspectionOfflineStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedDate =
        Calendar.current.startOfDay(for: Date())
    @State private var summary: MyTimeDay?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isEditorPresented = false
    @State private var isMonthPresented = false
    @State private var editingFreeEntry: MyTimeEntry?
    @State private var freeEntryToDelete: MyTimeEntry?
    @State private var deletingFreeEntryId: Int?
    @State private var loadRequestID: UUID?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && summary == nil {
                    ProgressView(
                        "Zeiten werden geladen …"
                    )
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                } else {
                    List {
                        Section {
                            HStack(spacing: 12) {
                                Button {
                                    moveDate(by: -1)
                                } label: {
                                    Image(
                                        systemName: "chevron.left"
                                    )
                                }
                                .buttonStyle(.borderless)

                                DatePicker(
                                    "Tag",
                                    selection: $selectedDate,
                                    displayedComponents: .date
                                )
                                .labelsHidden()
                                .frame(
                                    maxWidth: .infinity
                                )

                                Button {
                                    moveDate(by: 1)
                                } label: {
                                    Image(
                                        systemName: "chevron.right"
                                    )
                                }
                                .buttonStyle(.borderless)
                            }

                            if !Calendar.current.isDateInToday(
                                selectedDate
                            ) {
                                Button("Heute anzeigen") {
                                    selectedDate =
                                        Calendar.current
                                        .startOfDay(
                                            for: Date()
                                        )
                                }
                            }
                        }

                        if let summary {
                            Section("Tagesübersicht") {
                                summaryView(summary)
                            }

                            Section("Erfasste Zeiten") {
                                if summary.items.isEmpty {
                                    ContentUnavailableView(
                                        "Keine Zeiten",
                                        systemImage: "clock",
                                        description: Text(
                                            "Für diesen Tag wurden noch keine Zeiten erfasst."
                                        )
                                    )
                                } else {
                                    ForEach(
                                        summary.items
                                    ) { entry in
                                        entryRow(entry)
                                    }
                                }
                            }
                        }
                    }
                    .refreshable {
                        await session.loadMobileConfig()
                        await loadSummary(refresh: true)
                    }
                }
            }
            .navigationTitle("Zeiten")
            .toolbar {
                ToolbarItemGroup(
                    placement: .topBarTrailing
                ) {
                    Button {
                        isMonthPresented = true
                    } label: {
                        if horizontalSizeClass == .regular {
                            Label("Monat", systemImage: "calendar")
                                .labelStyle(.titleAndIcon)
                        } else {
                            Image(systemName: "calendar")
                        }
                    }
                    .accessibilityLabel("Monatsübersicht öffnen")

                    Button {
                        isEditorPresented = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(
                        "Freie Zeit erfassen"
                    )
                }
            }
            .refreshForCommissionChanges { await loadSummary() }
            .task(id: navigation.selectedTab == .times ? selectedDate : nil) {
                if navigation.selectedTab == .times {
                    await session.loadMobileConfig()
                    await loadSummary(refresh: true)
                }
            }
            .onChange(of: inspections.completionJobIds) { previous, current in
                if navigation.selectedTab == .times && !previous.isSubset(of: current) {
                    Task { await loadSummary(refresh: true) }
                }
            }
            .sheet(isPresented: $isMonthPresented) {
                NavigationStack {
                    MyTimeMonthView { date in
                        showDay(date)
                    }
                }
                .environmentObject(session)
            }
            .sheet(
                isPresented: $isEditorPresented
            ) {
                NavigationStack {
                    FreeTimeEntryFormView(
                        initialDate: selectedDate
                    ) { savedDate in
                        isEditorPresented = false
                        showDay(savedDate)
                    }
                }
                .environmentObject(session)
            }
            .sheet(item: $editingFreeEntry) { entry in
                NavigationStack {
                    FreeTimeEntryFormView(initialDate: selectedDate, editingEntry: entry) { savedDate in
                        editingFreeEntry = nil
                        showDay(savedDate)
                    }
                }
                .environmentObject(session)
            }
            .confirmationDialog(
                "Freie Zeitbuchung löschen?",
                isPresented: Binding(
                    get: { freeEntryToDelete != nil },
                    set: { if !$0 { freeEntryToDelete = nil } }
                ), titleVisibility: .visible, presenting: freeEntryToDelete
            ) { entry in
                Button("Löschen", role: .destructive) {
                    freeEntryToDelete = nil
                    Task { await deleteFreeTime(entry) }
                }
                Button("Abbrechen", role: .cancel) { freeEntryToDelete = nil }
            } message: { entry in
                Text("\(entry.taskTemplate?.displayTitle ?? "Freie Zeit") am \(Formatters.dateText(entry.serviceDate)) · \(WorkTimeText.duration(entry.minutes)) wird endgültig gelöscht.")
            }
            .alert(
                "Fehler",
                isPresented: Binding(
                    get: {
                        errorMessage != nil
                    },
                    set: { newValue in
                        if !newValue {
                            errorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func summaryView(
        _ summary: MyTimeDay
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if session.showWorkTimeTargetTimes {
                    valueCard(
                        title: "SOLL",
                        value: summary.expectedMinutes.map {
                            WorkTimeText.duration($0)
                        } ?? "Kein Profil"
                    )
                }

                valueCard(
                    title: "Erfasst",
                    value: WorkTimeText.duration(
                        summary.recordedMinutes
                    )
                )
            }

            if session.showWorkTimeTargetTimes {
                HStack {
                    if let difference =
                        summary.differenceMinutes
                    {
                        Text(
                            "Differenz: \(WorkTimeText.signedDuration(difference))"
                        )
                        .font(
                            .subheadline.weight(.semibold)
                        )
                    }

                    Spacer()

                    Text(summary.statusLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            summary.statusColor
                        )
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            summary.statusColor.opacity(0.14)
                        )
                        .clipShape(Capsule())
                }

                if let profile = summary.profile {
                    Text("Profil: \(profile.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let targetOverride =
                    summary.targetOverride
                {
                    Label(
                        targetOverride.reason,
                        systemImage:
                            "calendar.badge.exclamationmark"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func valueCard(
        title: String,
        value: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(value)
                .font(.headline)
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding(12)
        .background(
            Color(
                .secondarySystemGroupedBackground
            )
        )
        .clipShape(
            RoundedRectangle(cornerRadius: 12)
        )
    }

    @ViewBuilder
    private func entryRow(_ entry: MyTimeEntry) -> some View {
        if let inspection = entry.safetyInspection {
            linkedEntry(entry) {
                navigation.openSafetyInspection(id: inspection.id)
            }
        } else if let commission = entry.commission {
            linkedEntry(entry) {
                navigation.openCommission(id: commission.id)
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                entryContent(entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if canChangeFreeTime(entry) {
                    FreeTimeActionsView(
                        edit: { editingFreeEntry = entry },
                        delete: { freeEntryToDelete = entry }
                    )
                } else if deletingFreeEntryId == entry.id {
                    ProgressView("Wird gelöscht …")
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { freeTimeActions(entry) }
            .contextMenu { freeTimeActions(entry) }
        }
    }

    private func canChangeFreeTime(_ entry: MyTimeEntry) -> Bool {
        deletingFreeEntryId == nil && entry.allowsFreeTimeChanges(
            enabled: session.allowFreeTimeChanges, maxDays: session.freeTimeChangeDays
        )
    }

    @ViewBuilder
    private func freeTimeActions(_ entry: MyTimeEntry) -> some View {
        if canChangeFreeTime(entry) {
            Button("Bearbeiten", systemImage: "pencil") {
                editingFreeEntry = entry
            }
            .tint(.blue)
            Button("Löschen", systemImage: "trash", role: .destructive) {
                freeEntryToDelete = entry
            }
        }
    }

    private func deleteFreeTime(_ entry: MyTimeEntry) async {
        guard deletingFreeEntryId == nil else { return }
        guard canChangeFreeTime(entry) else {
            errorMessage = "Die Bearbeitung freier Zeiten ist deaktiviert oder die Änderungsfrist ist abgelaufen."
            return
        }
        deletingFreeEntryId = entry.id
        defer { deletingFreeEntryId = nil }
        do {
            try await session.apiClient.deleteFreeTimeEntry(entryId: entry.id, serviceDate: entry.serviceDate)
            await loadSummary(refresh: true)
        } catch {
            if !error.isRequestCancellation { errorMessage = error.localizedDescription }
        }
    }

    private func linkedEntry(
        _ entry: MyTimeEntry,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                entryContent(entry)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func entryContent(
        _ entry: MyTimeEntry
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(
                    entry.safetyInspection?.title
                    ?? entry.taskTemplate?.displayTitle
                    ?? "Keine Leistungsposition"
                )
                .font(.headline)

                Spacer()

                Text(
                    WorkTimeText.duration(
                        entry.minutes
                    )
                )
                .font(
                    .subheadline.weight(.semibold)
                )
            }

            if let inspection = entry.safetyInspection {
                Label(
                    inspection.objectAddress.map { "Prüfung · \($0)" } ?? "Prüfung",
                    systemImage: "checklist"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if let commission = entry.commission {
                Text(
                    "Auftrag \(commission.number) · \(commission.title)"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Label(
                    "Freie Zeit",
                    systemImage: "plus.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if let note = entry.note,
               !note.isEmpty
            {
                Text(note)
                    .font(.caption)
            }
        }
        .padding(.vertical, 3)
    }

    private func showDay(_ date: Date) {
        let day = Calendar.current.startOfDay(for: date)

        if day == selectedDate {
            Task {
                await loadSummary()
            }
        } else {
            selectedDate = day
        }
    }

    private func moveDate(by value: Int) {
        selectedDate = Calendar.current.date(
            byAdding: .day,
            value: value,
            to: selectedDate
        ) ?? selectedDate
    }

    private func loadSummary(refresh: Bool = false) async {
        guard !Task.isCancelled else {
            return
        }

        let date = selectedDate
        let requestID = UUID()
        loadRequestID = requestID
        isLoading = true
        errorMessage = nil

        if summary?.date != Formatters.apiDateText(date) {
            summary = nil
        }

        defer {
            if loadRequestID == requestID,
               selectedDate == date {
                isLoading = false
            }
        }

        do {
            let loadedSummary = try await session.apiClient
                .fetchMyTime(
                    date: date,
                    refresh: refresh
                )
            try Task.checkCancellation()

            guard loadRequestID == requestID,
                  selectedDate == date else {
                return
            }

            summary = loadedSummary
        } catch {
            if error.isRequestCancellation
                || loadRequestID != requestID
                || selectedDate != date {
                return
            }

            errorMessage = error.localizedDescription
        }
    }
}


private struct FreeTimeEntryFormView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var preferences = UserPreferencesStore.shared

    let onSaved: (Date) -> Void
    let editingEntry: MyTimeEntry?

    @State private var tasks: [TimeTask] = []
    @State private var selectedTaskId: Int?
    @State private var serviceDate: Date
    @State private var hoursText = ""
    @State private var note = ""
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        initialDate: Date,
        editingEntry: MyTimeEntry? = nil,
        onSaved: @escaping (Date) -> Void
    ) {
        self.onSaved = onSaved
        self.editingEntry = editingEntry
        _serviceDate = State(initialValue: editingEntry.flatMap { Formatters.dateFromApiDate($0.serviceDate) } ?? initialDate)
        _selectedTaskId = State(initialValue: editingEntry?.taskTemplate?.id)
        _hoursText = State(initialValue: editingEntry.map { WorkTimeText.hoursInput($0.minutes) } ?? "")
        _note = State(initialValue: editingEntry?.note ?? "")
    }

    var body: some View {
        Form {
            if isLoading {
                ProgressView(
                    "Leistungspositionen werden geladen …"
                )
            } else if tasks.isEmpty {
                ContentUnavailableView(
                    "Keine freie Leistungsposition",
                    systemImage:
                        "list.bullet.clipboard",
                    description: Text(
                        "Im Backend muss mindestens eine Leistungsposition für freie Zeiten freigegeben werden."
                    )
                )
            } else {
                Section("Freie Zeit") {
                    Picker(
                        "Leistungsposition",
                        selection: $selectedTaskId
                    ) {
                        Text("Bitte auswählen")
                            .tag(nil as Int?)

                        ForEach(tasks) { task in
                            Text(task.displayTitle)
                                .tag(task.id as Int?)
                        }
                    }

                    DatePicker(
                        "Leistungsdatum",
                        selection: $serviceDate,
                        displayedComponents: .date
                    )

                    TextField(
                        "Stunden",
                        text: $hoursText
                    )
                    .keyboardType(.decimalPad)

                    TextField(
                        "Notiz (optional)",
                        text: $note,
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                }
            }
        }
        .navigationTitle(editingEntry == nil ? "Freie Zeit erfassen" : "Freie Zeit bearbeiten")
        .interactiveDismissDisabled(isSaving)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(
                placement: .cancellationAction
            ) {
                Button("Abbrechen") {
                    dismiss()
                }
                .disabled(isSaving)
            }

            ToolbarItem(
                placement: .confirmationAction
            ) {
                Button("Speichern") {
                    Task {
                        await save()
                    }
                }
                .disabled(
                    selectedTaskId == nil
                    || parsedMinutes == nil
                    || isSaving
                )
            }
        }
        .task {
            await loadTasks()
        }
        .onChange(of: selectedTaskId) { _, value in
            guard let task = tasks.first(where: { $0.id == value }) else { return }
            preferences.values.lastFreeTimeTaskId = task.id
            if let craftId = task.craftActivity?.id {
                preferences.values.lastCraftActivityId = craftId
            }
        }
        .alert(
            "Fehler",
            isPresented: Binding(
                get: {
                    errorMessage != nil
                },
                set: { newValue in
                    if !newValue {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var parsedMinutes: Int? {
        guard let value = WorkTimeText.minutes(fromHours: hoursText),
              1...1440 ~= value else {
            return nil
        }

        return value
    }

    private func loadTasks() async {
        isLoading = true

        defer {
            isLoading = false
        }

        do {
            let loadedTasks = try await session.apiClient.fetchFreeTimeTasks()
            var availableTasks = loadedTasks
            if let original = editingEntry?.taskTemplate, !availableTasks.contains(where: { $0.id == original.id }) {
                availableTasks.append(original)
            }
            tasks = TimeTask.sortedForFreeTime(availableTasks)
            selectedTaskId = editingEntry?.taskTemplate?.id ?? preferences.preferredFreeTimeTask(in: tasks)
        } catch {
            if error.isRequestCancellation {
                return
            }

            errorMessage = error.localizedDescription
        }
    }

    private func save() async {
        guard let selectedTaskId,
              let parsedMinutes
        else {
            errorMessage = "Bitte Leistungsposition und gültige Stunden angeben."
            return
        }

        isSaving = true

        defer {
            isSaving = false
        }

        do {
            if let editingEntry {
                guard editingEntry.allowsFreeTimeChanges(enabled: session.allowFreeTimeChanges, maxDays: session.freeTimeChangeDays) else {
                    errorMessage = "Die Bearbeitung freier Zeiten ist deaktiviert oder die Änderungsfrist ist abgelaufen."
                    return
                }
                _ = try await session.apiClient.updateFreeTimeEntry(
                    entryId: editingEntry.id, previousServiceDate: editingEntry.serviceDate,
                    taskTemplateId: selectedTaskId, serviceDate: serviceDate, minutes: parsedMinutes, note: note
                )
            } else {
                _ = try await session.apiClient.addFreeTimeEntry(
                    taskTemplateId: selectedTaskId, serviceDate: serviceDate, minutes: parsedMinutes, note: note
                )
            }

            onSaved(serviceDate)
        } catch {
            if error.isRequestCancellation {
                return
            }

            errorMessage = error.localizedDescription
        }
    }
}

private extension MyTimeDay {
    var statusLabel: String {
        switch status {
        case "complete":
            return "SOLL erfüllt"
        case "missing":
            return "Stunden fehlen"
        case "missing_profile":
            return "Kein Profil"
        case "not_evaluated":
            return "Noch nicht bewertet"
        default:
            return status
        }
    }

    var statusColor: Color {
        switch status {
        case "complete":
            return .green
        case "missing":
            return .red
        case "not_evaluated":
            return .secondary
        default:
            return .orange
        }
    }
}
