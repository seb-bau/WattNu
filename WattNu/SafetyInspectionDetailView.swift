import PhotosUI
import SwiftUI
import UIKit

struct SafetyInspectionDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var inspections: SafetyInspectionOfflineStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var preferences = UserPreferencesStore.shared

    let jobId: Int
    var openedFromBuildingList = false
    let onCompletion: (SafetyInspectionJob) -> Void

    @State private var job: SafetyInspectionJob?
    @State private var overallNote = ""
    @State private var duration = InspectionDurationInput()
    @State private var storedOverallNote = ""
    @State private var isLoading = false
    @State private var isCompleting = false
    @State private var completionMinutes: Int?
    @State private var errorMessage: String?
    @State private var savingResultIds: Set<Int> = []
    @State private var editorTarget: ResultEditorTarget?
    @State private var completionReviewPresented = false
    @State private var loadRevision = 0
    @State private var contactsPresented = false
    @State private var blockExpansionOverrides: [Int: Bool] = [:]
    @State private var pendingNotPresent: InspectionNotPresentTarget?

    var body: some View {
        Group {
            if isLoading && job == nil {
                ProgressView(
                    "Prüfauftrag wird geladen …"
                )
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
            } else if let job {
                Form {
                    Section {
                        Text(job.template.name)
                            .font(.headline)

                        if let category = job.template.category {
                            Text(category.name)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        if let durationMinutes = job.durationMinutes {
                            LabeledContent("Tatsächliche Prüfzeit", value: "\(durationMinutes) Min.")
                        }

                        Text(job.objectTitle)
                            .font(.subheadline)

                        InspectionVisitBadge(
                            job: job,
                            showDetails: true
                        )

                        if openedFromBuildingList && job.canEdit && job.isOpenInspection {
                            InspectionVisitActions(jobs: [job], title: job.objectTitle)
                        }

                        if let location = job.object.location,
                           !location.isEmpty {
                            Text(location)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Text(
                            "\(job.progress.checkedCount) von \(job.progress.resultCount) Prüfpunkten bewertet"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        if job.isOverdue {
                            Label(
                                "Dieser Prüfauftrag ist überfällig.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .foregroundStyle(.red)
                        }
                        
                        if job.object.level == "use_unit" {
                            Button {
                                contactsPresented = true
                            } label: {
                                Label(
                                    "Bewohner und Kontaktdaten anzeigen",
                                    systemImage: "person.2.fill"
                                )
                            }
                        }

                        DisclosureGroup("Auftragsdaten") {
                            LabeledContent(
                                "Prüfgruppe",
                                value: job.group.name
                            )

                            LabeledContent(
                                "Status",
                                value: job.statusLabel
                            )

                            LabeledContent(
                                "Auszuführen",
                                value: "\(Formatters.dateText(job.dueFrom)) bis \(Formatters.dateText(job.dueTo))"
                            )

                            if let assignedUser = job.assignedUser {
                                LabeledContent(
                                    "Zuständig",
                                    value: assignedUser.displayName
                                )
                            }

                            if let department = job.department {
                                LabeledContent(
                                    "Abteilung",
                                    value: department.name
                                )
                            }

                            if let identifier = objectIdentifier(job) {
                                LabeledContent(
                                    job.object.levelLabel,
                                    value: identifier
                                )
                            }
                        }
                    }

                    if let playground = job.playground {
                        if job.canEdit, job.object.level == "playground", let token = playground.coordinateToken {
                            Section("Spielplatzstandort") {
                                PlaygroundLocationButton(playgroundName: playground.name) { location in
                                    try await inspections.updatePlaygroundCoordinates(
                                        jobId: job.id, latitude: location.coordinate.latitude,
                                        longitude: location.coordinate.longitude, coordinateToken: token
                                    )
                                }
                            }
                        }
                        Section("Prüfumfang") {
                            Text(playground.name)
                            if let label = playground.inspectionKindLabel {
                                LabeledContent("Prüfart", value: label)
                            }
                            if !job.isTerminal, let notice = playground.requirementsNotice {
                                Label(notice, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let replacementId = playground.replacementJobId {
                                NavigationLink("Neue Prüfung \(replacementId) öffnen") {
                                    relatedInspection(replacementId)
                                }
                            }
                            ForEach(playground.replacesJobIds ?? [], id: \.self) { previousId in
                                NavigationLink("Ersetzt Prüfung \(previousId)") {
                                    relatedInspection(previousId)
                                }
                            }
                            if let parentId = playground.parentJobId {
                                NavigationLink("Ergänzung zu Prüfung \(parentId)") {
                                    relatedInspection(parentId)
                                }
                            }
                            if playground.hasPendingSupplements {
                                Label("Zusätzlicher Prüfumfang ist noch offen.", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                            }
                            ForEach(playground.supplements) { supplement in
                                NavigationLink("Ergänzungsprüfung \(supplement.id)") {
                                    relatedInspection(supplement.id)
                                }
                            }
                        }
                    }
                    inspectionSections(job)

                    if job.canEdit {
                        Section("Abschluss") {
                            LabeledContent("Prüfzeit (Minuten)") {
                                TextField("Pflichtfeld", text: $duration.text)
                                    .multilineTextAlignment(.trailing)
                                    .keyboardType(.numberPad)
                                    .disabled(isCompleting)
                                    .accessibilityLabel("Prüfzeit in Minuten")
                                    .accessibilityIdentifier("inspection.durationMinutes")
                            }
                            Text("Geben Sie die gesamte Prüfzeit in ganzen Minuten ein (1 bis 1440). Eine vorgeschlagene Zeit können Sie ändern.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField(
                                "Notizen / Hinweise",
                                text: $overallNote,
                                axis: .vertical
                            )
                            .lineLimit(3...8)
                            .disabled(isCompleting)

                            Button {
                                requestCompletion()
                            } label: {
                                HStack {
                                    Spacer()

                                    if isCompleting {
                                        ProgressView()
                                    } else {
                                        Label(
                                            "Prüfung abschließen",
                                            systemImage: "checkmark.seal.fill"
                                        )
                                    }

                                    Spacer()
                                }
                            }
                            .disabled(
                                isCompleting
                                || !savingResultIds.isEmpty
                                || job.results?.isEmpty != false
                            )
                            .accessibilityIdentifier("inspection.complete")
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "Prüfauftrag nicht verfügbar",
                    systemImage: "exclamationmark.triangle"
                )
            }
        }
        .navigationDestination(item: $editorTarget) { target in
            SafetyInspectionResultEditorView(
                jobId: jobId,
                initialResult: target.result,
                canEdit: job?.canEdit == true && target.result.excludedReason == nil,
                initialState: target.requestedState,
                onChanged: updateCachedResult
            )
        }
        .sheet(isPresented: $completionReviewPresented) {
            completionReview
        }
        .sheet(item: $pendingNotPresent) { target in
            InspectionNotPresentView(target: target) { reason, confirmReplacement in
                applyNotPresent(target, reason: reason, confirmReplacement: confirmReplacement)
                pendingNotPresent = nil
            }
        }
        .sheet(isPresented: $contactsPresented) {
            NavigationStack {
                CommissionContactsView(inspectionJobId: jobId)
            }
        }
        .navigationTitle("Prüfauftrag")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(
                placement: .topBarTrailing
            ) {
                Button {
                    Task {
                        await loadJob()
                    }
                } label: {
                    Image(
                        systemName: "arrow.clockwise"
                    )
                }
                .disabled(
                    isLoading
                    || isCompleting
                    || !savingResultIds.isEmpty
                )
            }
        }
        .task {
            await loadJob()
            if openedFromBuildingList, let job, job.isOpenInspection, !Task.isCancelled {
                inspections.prepare([job])
            }
        }
        .onChange(of: preferences.expandAllInspectionBlocks) { _, _ in
            blockExpansionOverrides.removeAll()
        }
        .onChange(of: inspections.revision) { _, _ in
            if let cached = try? inspections.cachedJob(jobId) {
                acceptJob(cached)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await loadJob()
                }
            }
        }
        .confirmationDialog(
            "Prüfung abschließen?",
            isPresented: Binding(
                get: { completionMinutes != nil },
                set: { if !$0 { completionMinutes = nil } }
            ),
            titleVisibility: .visible,
            presenting: completionMinutes
        ) { minutes in
            Button("Prüfung abschließen") {
                Task {
                    await completeJob(durationMinutes: minutes)
                }
            }

            Button("Abbrechen", role: .cancel) {
            }
        } message: { minutes in
            Text("Es werden \(minutes) Min. gebucht. Nach dem Abschluss können die Prüfpunkte nicht mehr verändert werden.")
        }
        .alert(
            "Fehler",
            isPresented: Binding(
                get: {
                    errorMessage != nil
                },
                set: { visible in
                    if !visible {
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

    private func loadJob() async {
        guard !Task.isCancelled else { return }

        loadRevision += 1
        let requestedRevision = loadRevision
        isLoading = true

        if let cached = try? inspections.cachedJob(jobId) {
            acceptJob(cached)
        }

        defer {
            if requestedRevision == loadRevision {
                isLoading = false
            }
        }

        do {
            let loadedJob = try await session.apiClient
                .fetchSafetyInspection(id: jobId)

            guard !Task.isCancelled,
                  requestedRevision == loadRevision else {
                return
            }

            if session.apiClient.safetyInspectionStore != nil {
                if let current = try inspections.cachedJob(jobId) {
                    acceptJob(current)
                } else {
                    job = nil
                }
            } else {
                acceptJob(loadedJob)
            }
        } catch {
            guard !Task.isCancelled,
                  !error.isRequestCancellation,
                  requestedRevision == loadRevision else {
                return
            }

            errorMessage = error.localizedDescription
        }
    }

    private func relatedInspection(_ id: Int) -> AnyView {
        AnyView(SafetyInspectionDetailView(jobId: id, onCompletion: onCompletion))
    }

    private func acceptJob(_ value: SafetyInspectionJob) {
        if job?.id != value.id {
            duration = InspectionDurationInput()
            completionMinutes = nil
            blockExpansionOverrides.removeAll()
        }
        duration.suggestedMinutes = value.suggestedDurationMinutes
        let savedNote = value.overallNote ?? ""
        if overallNote == storedOverallNote {
            overallNote = savedNote
        }
        storedOverallNote = savedNote
        job = value
    }

    private func completeJob(durationMinutes: Int) async {
        guard !isCompleting, savingResultIds.isEmpty else { return }

        do {
            if session.apiClient.safetyInspectionStore != nil,
               let cached = try inspections.cachedJob(jobId) {
                acceptJob(cached)
            }

            guard let current = job,
                  current.canEdit,
                  current.results?.isEmpty == false else {
                return
            }

            guard incompleteResults.isEmpty else {
                completionReviewPresented = true
                return
            }

            isCompleting = true
            defer { isCompleting = false }

            let completed = try await session.apiClient
                .completeSafetyInspection(
                    jobId: jobId,
                    overallNote: normalizedOverallNote,
                    durationMinutes: durationMinutes
                )

            guard completed.id == jobId, SafetyInspectionListFilter.completed.matches(completed) else {
                throw APIError.invalidResponse
            }
            acceptJob(completed)
            onCompletion(completed)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    private func inspectionSections(_ job: SafetyInspectionJob) -> some View {
        ForEach(InspectionResultGroup.groups(for: job)) { group in
            Section(group.title) {
                if job.canEdit, let target = group.equipmentTarget, target.canApply {
                    Button(target.actionTitle) {
                        pendingNotPresent = target
                    }
                    .disabled(isLoading || isCompleting || !savingResultIds.isEmpty)
                    .accessibilityIdentifier("inspection.equipmentNotPresent.\(group.id)")
                }
                ForEach(group.sections) { section in
                    if section.blockKey != nil {
                        blockRows(section, job: job)
                    } else {
                        if group.equipmentId != nil, let heading = section.equipmentHeading {
                            Text(heading).font(.subheadline.bold())
                        }
                        ForEach(section.results) { result in
                            resultRow(result, job: job)
                        }
                    }
                }
            }
            .textCase(nil)
        }
    }

    private func applyNotPresent(_ target: InspectionNotPresentTarget, reason: String, confirmReplacement: Bool) {
        do {
            try inspections.markNotPresent(
                jobId: jobId, target: target, reason: reason, confirmReplacement: confirmReplacement
            )
            if let updated = try inspections.cachedJob(jobId) {
                acceptJob(updated)
            }
            if case .block(_, _, let sectionId) = target.id {
                blockExpansionOverrides[sectionId] = false
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @ViewBuilder
    private func blockRows(_ section: InspectionResultSection, job: SafetyInspectionJob) -> some View {
        let expanded = blockExpansionOverrides[section.id] ?? preferences.expandAllInspectionBlocks
        let remaining = section.remainingCount
        Button {
            blockExpansionOverrides[section.id] = !expanded
        } label: {
            HStack {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                Text(section.title).font(.headline)
                Spacer()
                Text(remaining == 0 ? "Erledigt" : "\(remaining) offen")
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("inspection.block.\(section.id)")
        .accessibilityValue(expanded ? "Ausgeklappt" : "Eingeklappt")
        if expanded {
            if job.canEdit, let target = section.blockTarget, target.canApply {
                Button(target.actionTitle) {
                    if target.requiresNotPresentNote {
                        pendingNotPresent = target
                    } else {
                        applyNotPresent(target, reason: "", confirmReplacement: false)
                    }
                }
                .disabled(isLoading || isCompleting || !savingResultIds.isEmpty)
                .accessibilityIdentifier("inspection.blockNotPresent.\(section.id)")
            }
            ForEach(section.results.indices, id: \.self) { index in
                let result = section.results[index]
                if let heading = result.playgroundBlock?.heading,
                   index == 0 || section.results[index - 1].sectionKey != result.sectionKey {
                    Text(heading).font(.subheadline.bold())
                }
                resultRow(result, job: job)
            }
        }
    }

    private func updateCachedResult(_ result: SafetyInspectionResult) {
        if let cached = try? inspections.cachedJob(jobId),
           let latest = cached.results?.first(
                where: { $0.id == result.id }
           ),
           latest.version >= result.version {
            acceptJob(cached)
            return
        }

        guard var currentJob = job,
              var results = currentJob.results,
              let index = results.firstIndex(
                where: { $0.id == result.id }
              ),
              results[index].version <= result.version else {
            return
        }

        results[index] = result
        currentJob.results = results

        currentJob.progress.checkedCount = results.filter {
            $0.state != "not_checked"
        }.count

        currentJob.progress.photoCount = results.reduce(0) {
            $0 + $1.photos.count
        }

        if currentJob.status == "planned",
           result.state != "not_checked" {
            currentJob.status = "in_progress"
        }

        job = currentJob
    }
    
    @ViewBuilder
    private func resultRow(
        _ result: SafetyInspectionResult,
        job: SafetyInspectionJob
    ) -> some View {
        let hasRating = result.state != "not_checked"
        let isBusy = isCompleting
            || savingResultIds.contains(result.id)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    openEditor(result)
                } label: {
                    SafetyInspectionResultRowView(result: result)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if job.canEdit && hasRating {
                    Button {
                        openEditor(result)
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Prüfpunkt bearbeiten")
                }
            }
            .disabled(isBusy)

            if let reason = result.excludedReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
            if job.canEdit && result.excludedReason == nil {
                if !hasRating {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                        Button {
                            Task {
                                await markResult(result, as: .noDefect)
                            }
                        } label: {
                            Text("Kein Mangel")
                                .fixedSize(
                                    horizontal: false,
                                    vertical: true
                                )
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: 44
                                )
                        }
                        .tint(.green)

                        Button {
                            openEditor(result, state: "defect_info")
                        } label: {
                            Text("Mangel")
                                .fixedSize(
                                    horizontal: false,
                                    vertical: true
                                )
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: 44
                                )
                        }
                        .tint(.red)

                        InspectionNotPresentActionView(resultId: result.id, isAllowed: result.allowNotPresent) {
                            Task {
                                await markResult(result, as: .notPresent)
                            }
                        }

                        Button {
                            openEditor(result)
                        } label: {
                            Text("Weitere Optionen")
                                .fixedSize(
                                    horizontal: false,
                                    vertical: true
                                )
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: 44
                                )
                        }
                    }
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .buttonStyle(.bordered)
                    .disabled(isBusy)
                }

                if savingResultIds.contains(result.id) {
                    ProgressView()
                }

                if hasRating && !result.completionIssues.isEmpty {
                    Text(
                        result.completionIssues.joined(separator: " ")
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private struct ResultEditorTarget: Hashable {
        let result: SafetyInspectionResult
        let requestedState: String?
    }

    private var incompleteResults: [SafetyInspectionResult] {
        (job?.results ?? [])
            .filter { !$0.completionIssues.isEmpty }
            .sorted {
                $0.positionIndex == $1.positionIndex
                    ? $0.id < $1.id
                    : $0.positionIndex < $1.positionIndex
            }
    }

    private var completionReview: some View {
        NavigationStack {
            List {
                if incompleteResults.isEmpty {
                    ContentUnavailableView(
                        "Alle Pflichtangaben sind vorhanden",
                        systemImage: "checkmark.circle",
                        description: Text(
                            "Du kannst zur Prüfung zurückkehren und sie abschließen."
                        )
                    )
                } else {
                    ForEach(incompleteResults) { result in
                        NavigationLink {
                            SafetyInspectionResultEditorView(
                                jobId: jobId,
                                initialResult: result,
                                canEdit: job?.canEdit == true,
                                onChanged: updateCachedResult
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(result.title)
                                    .font(.headline)

                                Text(
                                    result.completionIssues.joined(
                                        separator: " "
                                    )
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Fehlende Angaben")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zurück zur Prüfung") {
                        completionReviewPresented = false
                    }
                }
            }
        }
    }

    private func objectIdentifier(
        _ job: SafetyInspectionJob
    ) -> String? {
        switch job.object.level {
        case "economic_unit":
            return job.object.economicUnitIdnum
        case "building":
            return job.object.buildingIdnum
        case "use_unit":
            return job.object.useUnitIdnum
        default:
            return nil
        }
    }

    private func openEditor(
        _ result: SafetyInspectionResult,
        state: String? = nil
    ) {
        guard !isCompleting,
              !savingResultIds.contains(result.id) else {
            return
        }

        let current = job?.results?.first {
            $0.id == result.id
        } ?? result

        editorTarget = ResultEditorTarget(
            result: current,
            requestedState: state
        )
    }

    private func markResult(
        _ result: SafetyInspectionResult,
        as choice: SafetyInspectionResultChoice
    ) async {
        guard !isCompleting,
              !savingResultIds.contains(result.id),
              let currentJob = job,
              currentJob.canEdit,
              let current = currentJob.results?.first(
                where: { $0.id == result.id }
              ),
              current.state == "not_checked", current.excludedReason == nil,
              current.restrictionMessage(for: choice.rawValue) == nil else {
            return
        }

        if choice == .notPresent && !current.missingRequirements(for: choice.rawValue, note: nil).isEmpty {
            openEditor(current, state: choice.rawValue)
            return
        }

        savingResultIds.insert(current.id)
        defer { savingResultIds.remove(current.id) }

        do {
            let updated = try await session.apiClient
                .updateSafetyInspectionResult(
                    jobId: jobId,
                    resultId: current.id,
                    state: choice.rawValue,
                    note: current.note,
                    immediateAction: current.immediateAction,
                    version: current.version,
                    baseResult: InspectionResultSnapshot(current)
                )

            updateCachedResult(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func requestCompletion() {
        guard !isCompleting, savingResultIds.isEmpty else { return }

        do {
            if session.apiClient.safetyInspectionStore != nil,
               let cached = try inspections.cachedJob(jobId) {
                acceptJob(cached)
            }

            guard let current = job,
                  current.canEdit,
                  current.results?.isEmpty == false else {
                return
            }

            guard incompleteResults.isEmpty else {
                completionReviewPresented = true
                return
            }
            guard let minutes = duration.minutes else {
                errorMessage = InspectionDurationInput.validationMessage
                return
            }
            completionMinutes = minutes
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var normalizedOverallNote: String? {
        normalizedText(overallNote)
    }

    private func normalizedText(
        _ value: String
    ) -> String? {
        let normalized = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        return normalized.isEmpty
        ? nil
        : normalized
    }
}

private struct InspectionNotPresentView: View {
    let target: InspectionNotPresentTarget
    let confirm: (String, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var confirmReplacement = false

    private var replacementMessage: String {
        let count = target.replacements.count
        let defects = target.replacements.filter { ["defect_info", "defect_urgent"].contains($0.state) }.count
        return "Bereits bewertet: \(count). Davon mit Mangel: \(defects). Die bisherigen Bewertungen werden durch „Nicht vorhanden“ ersetzt. Notizen und Fotos bleiben erhalten."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(target.equipmentLabel).font(.headline)
                    if let title = target.blockTitle {
                        Text(title)
                    }
                    Text("Prüfpunkte für „Nicht vorhanden“: \(target.candidates.count)")
                    if target.candidates.count < target.applicableResults.count {
                        Text("Punkte mit fehlendem Pflichtfoto oder ohne diese Antwortmöglichkeit bleiben unverändert.")
                            .foregroundStyle(.secondary)
                    }
                    if !target.replacements.isEmpty {
                        Label(replacementMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                if target.requiresNotPresentNote {
                    Section("Gemeinsame Begründung") {
                        TextField("Begründung (Pflichtfeld)", text: $reason, axis: .vertical)
                            .lineLimit(3...6)
                            .accessibilityIdentifier("inspection.notPresentReason")
                        Text(target.isEquipment
                             ? "Die Begründung wird bei allen ausgewählten Prüfpunkten dieses Geräts ergänzt."
                             : "Die Begründung wird nur bei den Prüfpunkten ergänzt, die sie verlangen.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(target.actionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        if target.replacements.isEmpty {
                            confirm(reason, false)
                        } else {
                            confirmReplacement = true
                        }
                    }
                    .disabled(target.requiresNotPresentNote && reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .confirmationDialog("Bewertungen ersetzen?", isPresented: $confirmReplacement, titleVisibility: .visible) {
                        Button("Bewertungen ersetzen", role: .destructive) { confirm(reason, true) }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text(replacementMessage)
                    }
                }
            }
        }
    }
}

struct SafetyInspectionResultRowView: View {
    let result: SafetyInspectionResult

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(result.positionIndex + 1)")
                .font(.caption)
                .fontWeight(.bold)
                .frame(width: 28, height: 28)
                .background(
                    statusColor.opacity(0.15)
                )
                .foregroundStyle(statusColor)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 5) {
                if let catalogPosition = result.catalogPosition,
                   !catalogPosition.isEmpty {
                    Text("Katalogposition: \(catalogPosition)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Text(result.title)
                    .foregroundStyle(.primary)

                Text(result.stateLabel)
                    .font(.caption)
                    .foregroundStyle(statusColor)

                if !result.photos.isEmpty {
                    Label(
                        "\(result.photos.count) Fotos",
                        systemImage: "photo.on.rectangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusColor: Color {
        switch result.state {
        case "no_defect":
            return .green
        case "not_present":
            return .gray
        case "defect_info", "defect_urgent":
            return .red
        default:
            return .secondary
        }
    }
}

struct SafetyInspectionResultEditorView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var inspections: SafetyInspectionOfflineStore
    @Environment(\.dismiss) private var dismiss

    let jobId: Int
    let canEdit: Bool
    let onChanged: (SafetyInspectionResult) -> Void

    @State private var result: SafetyInspectionResult
    @State private var selectedState: String
    @State private var note: String
    @State private var immediateAction: String
    @State private var thumbnails: [Int: UIImage] = [:]
    @State private var selectedPhoto: SafetyInspectionPhoto?
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var photoPickerPresented = false
    @State private var cameraPresented = false
    @State private var sourceDialogPresented = false
    @State private var isSaving = false
    @State private var isUploading = false
    @State private var deletingPhotoIds: Set<Int> = []
    @State private var errorMessage: String?

    private let photoColumns = [
        GridItem(
            .adaptive(
                minimum: 100,
                maximum: 150
            ),
            spacing: 10
        )
    ]

    init(
        jobId: Int,
        initialResult: SafetyInspectionResult,
        canEdit: Bool,
        initialState: String? = nil,
        onChanged: @escaping (
            SafetyInspectionResult
        ) -> Void
    ) {
        self.jobId = jobId
        self.canEdit = canEdit
        self.onChanged = onChanged

        _result = State(
            initialValue: initialResult
        )
        _selectedState = State(
            initialValue: initialState ?? initialResult.state
        )
        _note = State(
            initialValue: initialResult.note ?? ""
        )
        _immediateAction = State(
            initialValue:
                initialResult.immediateAction ?? ""
        )
    }

    var body: some View {
        Form {
            Section("Prüfpunkt") {
                if let sectionTitle = result.sectionTitle {
                    Text(sectionTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let catalogPosition = result.catalogPosition,
                   !catalogPosition.isEmpty {
                    LabeledContent("Katalogposition", value: catalogPosition)
                }
                
                Text(result.title)
                    .font(.headline)

                if let description = result.description,
                   !description.isEmpty {
                    Text(description)
                        .foregroundStyle(.secondary)
                }

                if let helpText = result.helpText,
                   !helpText.isEmpty {
                    Label(
                        helpText,
                        systemImage: "info.circle"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }

            Section("Ergebnis") {
                Picker(
                    "Bewertung",
                    selection: $selectedState
                ) {
                    ForEach(SafetyInspectionResultChoice.available(for: result)) { choice in
                        Text(choice.label)
                            .tag(
                                choice.rawValue
                            )
                    }
                }
                .disabled(!canEdit)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Feststellung")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextEditor(text: $note)
                        .frame(minHeight: 90)
                        .disabled(!canEdit)
                }
                
                if result.requiresNote(for: selectedState),
                   note.trimmingCharacters(
                        in: .whitespacesAndNewlines
                   ).isEmpty {
                    Text(
                        selectedState == "not_present"
                            ? "Bitte eine Begründung eingeben."
                            : "Für den Abschluss fehlt die Mangelbeschreibung."
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }

                if isDefectState {
                    VStack(
                        alignment: .leading,
                        spacing: 6
                    ) {
                        Text("Sofortmaßnahme")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        TextEditor(
                            text: $immediateAction
                        )
                        .frame(minHeight: 75)
                        .disabled(!canEdit)
                    }
                }

                if photoRequired {
                    Label(
                        "Für dieses Ergebnis ist mindestens "
                        + "ein Foto erforderlich.",
                        systemImage: "camera.fill"
                    )
                    .font(.subheadline)
                    .foregroundStyle(
                        result.photos.isEmpty
                        ? Color.red
                        : Color.green
                    )
                }
            }

            Section("Fotos") {
                if result.photos.isEmpty {
                    ContentUnavailableView(
                        "Keine Fotos",
                        systemImage: "photo.on.rectangle",
                        description: Text(
                            "Zu diesem Prüfpunkt wurden noch "
                            + "keine Fotos gespeichert."
                        )
                    )
                    .frame(minHeight: 130)
                } else {
                    LazyVGrid(
                        columns: photoColumns,
                        spacing: 10
                    ) {
                        ForEach(result.photos) { photo in
                            photoTile(photo)
                        }
                    }
                    .padding(.vertical, 6)
                }

                if canEdit {
                    Button {
                        sourceDialogPresented = true
                    } label: {
                        HStack {
                            Spacer()

                            if isUploading {
                                ProgressView()
                            } else {
                                Label(
                                    "Fotos hinzufügen",
                                    systemImage: "camera.fill"
                                )
                            }

                            Spacer()
                        }
                    }
                    .disabled(isUploading)
                }
            }
            
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canEdit {
                Button {
                    Task {
                        await saveResult()
                    }
                } label: {
                    HStack {
                        Spacer()

                        if isSaving {
                            ProgressView()
                        } else {
                            Label(
                                "Prüfpunkt speichern",
                                systemImage: "checkmark"
                            )
                        }

                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canSave)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .navigationTitle(result.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadThumbnails()
        }
        .onChange(of: inspections.revision) { _, _ in
            if let cached = try? inspections.cachedJob(jobId),
               let updated = cached.results?.first(where: { $0.id == result.id }) {
                let previous = Dictionary(
                    uniqueKeysWithValues: result.photos.map {
                        ($0.publicId, $0.id)
                    }
                )
                for photo in updated.photos {
                    if let oldId = previous[photo.publicId],
                       let image = thumbnails[oldId] {
                        thumbnails[photo.id] = image
                    }
                }
                result.photos = updated.photos
            }
        }
        .confirmationDialog(
            "Foto hinzufügen",
            isPresented: $sourceDialogPresented,
            titleVisibility: .visible
        ) {
            if UIImagePickerController
                .isSourceTypeAvailable(.camera) {
                Button("Kamera") {
                    cameraPresented = true
                }
            }

            Button("Fotomediathek") {
                photoPickerPresented = true
            }

            Button("Abbrechen", role: .cancel) {
            }
        }
        .photosPicker(
            isPresented: $photoPickerPresented,
            selection: $selectedPhotoItems,
            maxSelectionCount: 0,
            matching: .images
        )
        .onChange(
            of: selectedPhotoItems
        ) { _, newItems in
            guard !newItems.isEmpty else {
                return
            }

            Task {
                await importPhotoItems(newItems)
            }
        }
        .sheet(
            isPresented: $cameraPresented
        ) {
            CameraImagePicker { image in
                Task {
                    await uploadImage(
                        image,
                        source: "camera"
                    )
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $selectedPhoto) { photo in
            SafetyInspectionPhotoPreview(
                photo: photo
            )
            .environmentObject(session)
        }
        .alert(
            "Fehler",
            isPresented: Binding(
                get: {
                    errorMessage != nil
                },
                set: { visible in
                    if !visible {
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

    @ViewBuilder
    private func photoTile(
        _ photo: SafetyInspectionPhoto
    ) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                selectedPhoto = photo
            } label: {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: 12
                    )
                    .fill(
                        Color.secondary.opacity(0.12)
                    )

                    if let image = thumbnails[photo.id] {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 112)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: 12
                    )
                )
            }
            .buttonStyle(.plain)

            if canEdit {
                Button(role: .destructive) {
                    Task {
                        await deletePhoto(photo)
                    }
                } label: {
                    if deletingPhotoIds.contains(
                        photo.id
                    ) {
                        ProgressView()
                            .padding(7)
                    } else {
                        Image(systemName: "trash.fill")
                            .font(.caption)
                            .padding(8)
                            .background(
                                .ultraThinMaterial
                            )
                            .clipShape(Circle())
                    }
                }
                .disabled(
                    deletingPhotoIds.contains(
                        photo.id
                    )
                )
                .padding(5)
            }
        }
    }

    private var canSave: Bool {
        canEdit && !isSaving && !isUploading && deletingPhotoIds.isEmpty
            && result.restrictionMessage(for: selectedState) == nil
            && (selectedState != "not_present" || !result.requiresNote(for: selectedState) || normalizedText(note) != nil)
    }

    private func saveResult() async {
        guard canSave else { return }

        isSaving = true

        defer {
            isSaving = false
        }

        do {
            let updatedResult =
                try await session.apiClient
                    .updateSafetyInspectionResult(
                        jobId: jobId,
                        resultId: result.id,
                        state: selectedState,
                        note: normalizedText(note),
                        immediateAction:
                            isDefectState
                            ? normalizedText(
                                immediateAction
                            )
                            : nil,
                        version: result.version,
                        baseResult: InspectionResultSnapshot(result)
                    )

            result = updatedResult
            selectedState = updatedResult.state
            note = updatedResult.note ?? ""
            immediateAction =
                updatedResult.immediateAction ?? ""

            onChanged(updatedResult)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importPhotoItems(
        _ items: [PhotosPickerItem]
    ) async {
        defer {
            selectedPhotoItems = []
        }

        for item in items {
            do {
                guard let data = try await item
                    .loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    errorMessage = (
                        "Ein ausgewähltes Bild konnte "
                        + "nicht gelesen werden."
                    )
                    continue
                }

                await uploadImage(
                    image,
                    source: "gallery"
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func uploadImage(
        _ image: UIImage,
        source: String
    ) async {
        let scale = min(
            1,
            2560 / max(image.size.width, image.size.height)
        )
        let size = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let normalized = UIGraphicsImageRenderer(
            size: size,
            format: format
        ).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }

        guard let imageData = normalized.jpegData(compressionQuality: 0.82) else {
            errorMessage = (
                "Das Foto konnte nicht "
                + "vorbereitet werden."
            )
            return
        }

        isUploading = true

        defer {
            isUploading = false
        }

        do {
            let response =
                try await session.apiClient
                    .uploadSafetyInspectionPhoto(
                        jobId: jobId,
                        resultId: result.id,
                        imageData: imageData,
                        source: source
                    )

            if let index = result.photos.firstIndex(
                where: {
                    $0.id == response.item.id
                }
            ) {
                result.photos[index] = response.item
            } else {
                result.photos.append(response.item)
            }

            onChanged(result)
            await loadThumbnail(
                for: response.item
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deletePhoto(
        _ photo: SafetyInspectionPhoto
    ) async {
        guard !deletingPhotoIds.contains(
            photo.id
        ) else {
            return
        }

        deletingPhotoIds.insert(photo.id)

        defer {
            deletingPhotoIds.remove(photo.id)
        }

        do {
            try await session.apiClient
                .deleteSafetyInspectionPhoto(
                    jobId: jobId,
                    resultId: result.id,
                    photoId: photo.id
                )

            result.photos.removeAll {
                $0.id == photo.id
            }
            thumbnails[photo.id] = nil
            onChanged(result)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadThumbnails() async {
        for photo in result.photos {
            if thumbnails[photo.id] == nil {
                await loadThumbnail(for: photo)
            }
        }
    }

    private func loadThumbnail(
        for photo: SafetyInspectionPhoto
    ) async {
        do {
            let data = try await session.apiClient
                .downloadSafetyInspectionPhoto(
                    path: photo.thumbnailPath
                )

            if let image = UIImage(data: data) {
                thumbnails[photo.id] = image
            }
        } catch {
            if !error.isRequestCancellation,
               !InspectionOfflineError.isConnectionError(error),
               errorMessage == nil {
                errorMessage = error.localizedDescription
            }
        }
    }

    private var isDefectState: Bool {
        selectedState == "defect_info"
        || selectedState == "defect_urgent"
    }

    private var photoRequired: Bool {
        result.requiresPhoto(for: selectedState)
    }

    private func normalizedText(
        _ value: String
    ) -> String? {
        let normalized = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        return normalized.isEmpty
        ? nil
        : normalized
    }
}

struct SafetyInspectionPhotoPreview: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var inspections: SafetyInspectionOfflineStore
    @Environment(\.dismiss) private var dismiss

    let photo: SafetyInspectionPhoto

    @State private var image: UIImage?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ScrollView(
                        [.horizontal, .vertical]
                    ) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
                } else if let errorMessage {
                    ContentUnavailableView(
                        "Foto nicht verfügbar",
                        systemImage:
                            "photo.badge.exclamationmark",
                        description: Text(
                            errorMessage
                        )
                    )
                } else {
                    ProgressView(
                        "Foto wird geladen …"
                    )
                }
            }
            .navigationTitle(photo.sourceLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button("Schließen") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadImage()
            }
        }
    }

    private func loadImage() async {
        do {
            let data = try await session.apiClient
                .downloadSafetyInspectionPhoto(
                    path: photo.contentPath
                )

            image = UIImage(data: data)

            if image == nil {
                errorMessage = (
                    "Die Bilddatei konnte "
                    + "nicht gelesen werden."
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

enum SafetyInspectionResultChoice: String, CaseIterable, Identifiable {
    case notChecked = "not_checked"
    case noDefect = "no_defect"
    case notPresent = "not_present"
    case defect = "defect_info"
    case urgentDefect = "defect_urgent"

    static func available(for result: SafetyInspectionResult) -> [Self] {
        allCases.filter { result.restrictionMessage(for: $0.rawValue) == nil }
    }

    var id: String {
        rawValue
    }

    var label: String {
        switch self {
        case .notChecked:
            return "Nicht geprüft"
        case .noDefect:
            return "Kein Mangel"
        case .notPresent:
            return "Nicht vorhanden"
        case .defect:
            return "Mangel"
        case .urgentDefect:
            return "Dringender Mangel"
        }
    }
}


