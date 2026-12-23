import SwiftUI
import CoreLocation
import UIKit

struct SafetyInspectionListView: View {
    private struct InspectionMapRoute: Hashable {}

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var inspections: SafetyInspectionOfflineStore
    @EnvironmentObject private var locationStore: LocationStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var preferences = UserPreferencesStore.shared
    @ObservedObject private var categoryIcons = InspectionCategoryIconStore.shared

    let category: SafetyInspectionCategory?
    private let loadsRemoteData: Bool

    init(category: SafetyInspectionCategory? = nil, initialJobs: [SafetyInspectionJob] = [], loadsRemoteData: Bool = true) {
        self.category = category
        self.loadsRemoteData = loadsRemoteData
        _jobs = State(initialValue: initialJobs)
    }

    private var isCategoryOverview: Bool {
        preferences.inspectionCategoriesAsFolders && category == nil
    }

    @State private var jobs: [SafetyInspectionJob] = []
    @State private var inspectionUsers: [AppUser] = []
    @State private var isSearchVisible = false
    @State private var isFilterPresented = false
    @State private var isLoading = false
    @State private var isLoadingUsers = false
    @State private var usersLoadRevision = 0
    @State private var loadRevision = 0
    @State private var errorMessage: String?
    private var toolbarActions: [ToolbarAction] {
        if isCategoryOverview {
            return []
        }
        return [
            ToolbarAction(id: "filter", title: "Filter anzeigen", systemImage: "line.3.horizontal.decrease.circle") {
                isFilterPresented = true
            },
            ToolbarAction(id: "search", title: isSearchExpanded ? "Suche ausblenden" : "Suche anzeigen", systemImage: "magnifyingglass") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isSearchVisible = !isSearchExpanded
                    if !isSearchVisible { navigation.safetyInspectionSearchText = "" }
                }
            },
            ToolbarAction(id: "map", title: "Karte anzeigen", systemImage: "map") {
                navigation.safetyInspectionPath.append(InspectionMapRoute())
            }
        ]
    }

    private var visitFilter: InspectionVisitFilter {
        InspectionVisitFilter(rawValue: preferences.values.inspectionVisit) ?? .all
    }
    
    private var selectedTemplateId: Int? {
        guard let id = preferences.values.inspectionTemplateId else { return nil }
        return !preferences.inspectionCategoriesAsFolders || availableTemplates.contains { $0.id == id } ? id : nil
    }
    private var selectedCategoryId: Int? {
        preferences.inspectionCategoriesAsFolders ? category?.id : preferences.values.inspectionCategoryId
    }

    private var availableCategories: [SafetyInspectionCategory] {
        let fallback = jobs.contains { $0.template.category == nil }
            ? [SafetyInspectionCategory(id: 0, name: "Ohne Kategorie")] : []
        return Dictionary(grouping: jobs.compactMap(\.template.category) + categoryIcons.categories + fallback, by: \.id)
            .compactMap { $0.value.first }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var availableTemplates: [SafetyInspectionTemplateSummary] {
        Dictionary(grouping: jobs.filter { !preferences.inspectionCategoriesAsFolders || $0.matchesInspectionCategory(selectedCategoryId) }, by: \.template.id)
            .compactMap { $0.value.first?.template }
            .sorted { left, right in
                let comparison = left.name.localizedStandardCompare(right.name)
                return comparison == .orderedSame
                    ? left.id < right.id
                    : comparison == .orderedAscending
            }
    }
    
    private var ownerFilter: CommissionOwnerFilter {
        navigation.safetyInspectionOwnerFilter
    }

    private var statusFilter: SafetyInspectionListFilter {
        navigation.safetyInspectionStatusFilter
    }

    private var isSearchExpanded: Bool {
        isSearchVisible || !navigation.safetyInspectionSearchText.isEmpty
    }

    private var colleagueUsers: [AppUser] {
        inspectionUsers
            .filter { $0.id != session.user?.id }
            .sorted {
                $0.displayName.localizedCaseInsensitiveCompare(
                    $1.displayName
                ) == .orderedAscending
            }
    }

    private var ownerFilterLabel: String {
        switch ownerFilter {
        case .mine:
            return "Meine"
        case .all:
            return "Alle"
        case .user(let userId):
            return inspectionUsers.first {
                $0.id == userId
            }?.displayName ?? "Kollege"
        }
    }
    
    private var loadStatus: SafetyInspectionListFilter {
        switch statusFilter {
        case .active, .planned, .inProgress:
            return .active
        default:
            return statusFilter
        }
    }

    private var visibleBuildings: [InspectionBuildingGroup] {
        InspectionBuildingGroup.sortedByDistance(filteredJobs) { coordinate in
            locationStore.distanceMeters(latitude: coordinate.latitude, longitude: coordinate.longitude)
        }
    }

    private var filteredJobs: [SafetyInspectionJob] {
        let today = Formatters.apiDateText(Date())
        let categoryId = selectedCategoryId
        let templateId = selectedTemplateId
        let searchText = navigation.safetyInspectionSearchText
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return jobs.filter { job in
            let matchesOwner: Bool

            switch ownerFilter {
            case .mine:
                matchesOwner = job.assignedUser?.id == session.user?.id
            case .user(let userId):
                matchesOwner = job.assignedUser?.id == userId
            case .all:
                matchesOwner = true
            }

            return matchesOwner
                && job.matchesInspectionCategory(categoryId)
                && (templateId == nil || job.template.id == templateId)
                && statusFilter.matches(job)
                && visitFilter.matches(job, today: today)
                && (searchText.isEmpty || job.matchesSearch(searchText))
        }
    }

        private var filterSummary: String {
            var parts = [ownerFilterLabel, statusFilter.label]

            if let selectedCategoryId {
                parts.append(availableCategories.first { $0.id == selectedCategoryId }?.name ?? "Kategorie \(selectedCategoryId)")
            }

            if let selectedTemplateId {
                let name = availableTemplates.first {
                    $0.id == selectedTemplateId
                }?.name ?? "Prüfdetailplan \(selectedTemplateId)"
                parts.append(name)
            }

            if visitFilter != .all {
                parts.append(visitFilter.label)
            }

            return parts.joined(separator: " · ")
        }

    private func filterHeader(buildingCount: Int, jobCount: Int) -> some View {
        HStack(spacing: 8) {
            Text(filterSummary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            Text(
                isLoading || isLoadingUsers
                    ? "Wird geladen …"
                    : "\(buildingCount) Gebäude · \(jobCount) Prüfungen"
            )
            .layoutPriority(1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
    }

        private var filterSheet: some View {
            NavigationStack {
                Form {
                    Section("Auswahl") {
                        Picker(
                            "Zuständigkeit",
                            selection: $navigation.safetyInspectionOwnerFilter
                        ) {
                            Text("Meine")
                                .tag(CommissionOwnerFilter.mine)

                            ForEach(colleagueUsers) { user in
                                Text(user.displayName)
                                    .tag(CommissionOwnerFilter.user(user.id))
                            }

                            Text("Alle")
                                .tag(CommissionOwnerFilter.all)
                        }

                        Picker(
                            "Status",
                            selection: $navigation.safetyInspectionStatusFilter
                        ) {
                            ForEach(SafetyInspectionListFilter.allCases) { filter in
                                Text(filter.label).tag(filter)
                            }
                        }

                        if !preferences.inspectionCategoriesAsFolders {
                            Picker("Kategorie", selection: $preferences.values.inspectionCategoryId) {
                                Label("Alle Kategorien", systemImage: "folder").tag(Int?.none)
                                ForEach(availableCategories) { category in
                                    InspectionCategoryLabel(category: category).tag(Optional(category.id))
                                }
                                if let selectedCategoryId,
                                   !availableCategories.contains(where: { $0.id == selectedCategoryId }) {
                                    Text("Kategorie \(selectedCategoryId)").tag(Optional(selectedCategoryId))
                                }
                            }
                            .accessibilityIdentifier("inspection.categoryFilter")
                        }

                        Picker(
                            "Prüfdetailplan",
                            selection: Binding(get: { selectedTemplateId }, set: { preferences.values.inspectionTemplateId = $0 })
                        ) {
                            Text("Alle Prüfdetailpläne")
                                .tag(Int?.none)

                            ForEach(availableTemplates, id: \.id) { template in
                                Text(template.name)
                                    .tag(Optional(template.id))
                            }

                            if let selectedTemplateId,
                               !availableTemplates.contains(
                                   where: { $0.id == selectedTemplateId }
                               ) {
                                Text("Prüfdetailplan \(selectedTemplateId)")
                                    .tag(Optional(selectedTemplateId))
                            }
                        }

                        Picker(
                            "Besuchsvermerke",
                            selection: Binding(get: { visitFilter }, set: { preferences.values.inspectionVisit = $0.rawValue })
                        ) {
                            ForEach(InspectionVisitFilter.allCases) { filter in
                                Text(filter.label).tag(filter)
                            }
                        }
                    }

                    Section {
                        Button("Filter zurücksetzen") {
                            navigation.safetyInspectionOwnerFilter = .mine
                            navigation.safetyInspectionStatusFilter = .active
                            preferences.values.inspectionTemplateId = nil
                            preferences.values.inspectionCategoryId = nil
                            preferences.values.inspectionVisit = InspectionVisitFilter.all.rawValue
                        }
                    }
                }
                .pickerStyle(.navigationLink)
                .navigationTitle("Filter")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") {
                            isFilterPresented = false
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }

    var body: some View {
        Group {
            if category == nil {
                NavigationStack(path: $navigation.safetyInspectionPath) {
                    screen
                        .navigationDestination(for: SafetyInspectionCategory.self) { category in
                            SafetyInspectionListView(category: category, initialJobs: loadsRemoteData ? [] : jobs, loadsRemoteData: loadsRemoteData)
                        }
                        .navigationDestination(for: InspectionBuildingRoute.self) { route in
                            if let jobId = route.singleJobId {
                                SafetyInspectionDetailView(
                                    jobId: jobId, openedFromBuildingList: true, onCompletion: returnAfterCompletion
                                )
                            } else {
                                InspectionBuildingView(route: route)
                            }
                        }
                        .navigationDestination(for: SafetyInspectionJob.self) { job in
                            SafetyInspectionDetailView(jobId: job.id, onCompletion: returnAfterCompletion)
                        }
                        .navigationDestination(for: Int.self) { jobId in
                            SafetyInspectionDetailView(jobId: jobId, onCompletion: returnAfterCompletion)
                        }
                }
                .overlay(alignment: .bottom) {
                    if let notice = navigation.inspectionCompletionNotice {
                        completionNotice(id: notice)
                    }
                }
            } else {
                screen
            }
        }
        .onChange(of: preferences.inspectionCategoriesAsFolders) { _, _ in
            if category == nil { navigation.safetyInspectionPath = NavigationPath() }
        }
    }

    private func returnAfterCompletion(_ job: SafetyInspectionJob) {
        navigation.returnAfterCompletingInspection(job, in: inspections)
    }

    private func completionNotice(id: UUID) -> some View {
        let message = "Prüfung abgeschlossen"
        return HStack {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(message)
        }
        .font(.headline)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.green.opacity(0.12), in: Capsule())
        .background(.regularMaterial, in: Capsule())
        .padding()
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inspection.completed")
        .task(id: id) {
            UIAccessibility.post(notification: .announcement, argument: message)
            try? await Task.sleep(for: .seconds(3))
            guard navigation.inspectionCompletionNotice == id else { return }
            withAnimation(.easeOut) { navigation.inspectionCompletionNotice = nil }
        }
    }

    private var categoryOverview: some View {
        List {
            ForEach(availableCategories) { category in
                NavigationLink(value: category) {
                    InspectionCategoryLabel(category: category)
                        .padding(.vertical, 6)
                }
                .accessibilityIdentifier("inspection.category.\(category.id)")
            }
        }
        .overlay {
            if availableCategories.isEmpty {
                ContentUnavailableView("Keine Prüfkategorien", systemImage: "folder", description: Text("Es sind noch keine Kategorien verfügbar. Zum Aktualisieren nach unten ziehen."))
                    .allowsHitTesting(false)
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await loadInitialData(refresh: true) }
        .accessibilityIdentifier("inspection.categories")
    }

    private var screen: some View {
        let buildings = isCategoryOverview ? [] : visibleBuildings
        let jobCount = buildings.reduce(0) { $0 + $1.jobs.count }
        return VStack(spacing: 0) {
                if !isCategoryOverview {
                    filterHeader(buildingCount: buildings.count, jobCount: jobCount)
                        .navigationDestination(for: InspectionMapRoute.self) { _ in
                            CommissionMapView(
                                safetyInspections: filteredJobs,
                                inspectionSelectionLabel: filterSummary,
                                initialDisplayMode: .safetyInspections,
                                loadsRemoteData: loadsRemoteData
                            )
                        }
                }
                
                if !isCategoryOverview && isSearchExpanded {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)

                        TextField(
                            "Adresse, Gebäude oder Prüfdetailplan",
                            text: $navigation.safetyInspectionSearchText
                        )

                        if !navigation.safetyInspectionSearchText.isEmpty {
                            Button {
                                navigation.safetyInspectionSearchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .background(Color(.systemGroupedBackground))
                }

                Group {
                    if isCategoryOverview {
                        categoryOverview
                    } else {
                        List {
                            ForEach(buildings) { building in
                                Section {
                                    NavigationLink(value: building.route(
                                        scope: ownerFilter.scope.rawValue,
                                        userId: ownerFilter.userId,
                                        initialStatus: statusFilter.rawValue,
                                        templateId: selectedTemplateId,
                                        categoryId: selectedCategoryId
                                    )) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(building.title)
                                                .font(.headline)

                                            if !building.subtitle.isEmpty {
                                                Text(building.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Text(building.summary)
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.vertical, 4)
                                    }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .listSectionSpacing(.compact)
                        .scrollBounceBehavior(.always, axes: .vertical)
                        .overlay {
                            Group {
                                if (isLoading || isLoadingUsers) && buildings.isEmpty {
                                    ProgressView("Prüfaufträge werden geladen …")
                                } else if buildings.isEmpty {
                                    ContentUnavailableView("Keine passenden Gebäude", systemImage: "checklist", description: Text("Es sind aktuell keine passenden Prüfaufträge vorhanden."))
                                }
                            }
                            .allowsHitTesting(false)
                        }
                        .refreshable {
                            await loadInitialData(refresh: true)
                        }
                        .accessibilityIdentifier("inspections.list")
                    }
                }
            }
            .navigationTitle(category?.name ?? "Prüfungen")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isFilterPresented) {
                filterSheet
            }
            .toolbar {
                ToolbarActions(identifier: "inspections.actions", actions: toolbarActions)
            }
            .task {
                await loadInitialData()
            }
            .task(id: availableCategories) {
                if loadsRemoteData {
                    await categoryIcons.prepare(categories: availableCategories, apiClient: session.apiClient)
                }
            }
            .onChange(of: ownerFilter) { _, _ in
                Task {
                    await loadJobs()
                }
            }
            .onChange(of: statusFilter) { _, _ in
                Task {
                    await loadJobs()
                }
            }
            .onChange(of: inspections.revision) { _, _ in
                if let cached = try? inspections.cachedUsers() {
                    inspectionUsers = cached
                }

                if let cached = try? inspections.cachedJobs(
                    status: loadStatus.rawValue,
                    scope: ownerFilter.scope.rawValue,
                    userId: ownerFilter.userId
                ) {
                    jobs = cached
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task {
                        await loadInitialData()
                    }
                }
            }
            .alert(
                "Fehler",
                isPresented: Binding(
                    get: { errorMessage != nil },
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

    @MainActor
    private func loadInitialData(refresh: Bool = false) async {
        guard loadsRemoteData, !Task.isCancelled else { return }

        locationStore.requestLocation()

        async let userLoad: Void = loadInspectionUsers(refresh: refresh)
        async let jobLoad: Void = loadJobs(refresh: refresh)

        _ = await (userLoad, jobLoad)
        if category == nil {
            try? await categoryIcons.loadCatalog(apiClient: session.apiClient)
        }
    }

    @MainActor
    private func loadInspectionUsers(refresh: Bool = false) async {
        guard loadsRemoteData, !Task.isCancelled else { return }

        usersLoadRevision += 1
        let requestedRevision = usersLoadRevision
        isLoadingUsers = true
        if let cached = try? inspections.cachedUsers() {
            inspectionUsers = cached
        }

        defer {
            if requestedRevision == usersLoadRevision {
                isLoadingUsers = false
            }
        }

        do {
            let users = try await session.apiClient.fetchSafetyInspectionUsers(refresh: refresh)

            guard !Task.isCancelled,
                  requestedRevision == usersLoadRevision else {
                return
            }

            inspectionUsers = users

            if case .user(let userId) = ownerFilter,
               !users.contains(where: { $0.id == userId }) {
                navigation.safetyInspectionOwnerFilter = .mine
            }
        } catch {
            if error.isRequestCancellation
                || Task.isCancelled
                || requestedRevision != usersLoadRevision {
                return
            }

            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadJobs(refresh: Bool = false) async {
        guard loadsRemoteData, !Task.isCancelled else { return }

        loadRevision += 1
        let requestedRevision = loadRevision
        let requestedOwner = ownerFilter
        let requestedStatus = statusFilter
        let requestedLoadStatus = loadStatus
        isLoading = true
        if let cached = try? inspections.cachedJobs(
            status: requestedLoadStatus.rawValue,
            scope: requestedOwner.scope.rawValue,
            userId: requestedOwner.userId
        ) {
            jobs = cached
        }

        defer {
            if requestedRevision == loadRevision {
                isLoading = false
            }
        }

        do {
            let loadedJobs = try await session.apiClient.fetchSafetyInspections(
                status: requestedLoadStatus.rawValue,
                scope: requestedOwner.scope.rawValue,
                userId: requestedOwner.userId,
                refresh: refresh
            )

            guard !Task.isCancelled,
                  requestedRevision == loadRevision,
                  requestedOwner == ownerFilter,
                  requestedStatus == statusFilter else {
                return
            }

            if session.apiClient.safetyInspectionStore != nil {
                jobs = try inspections.cachedJobs(
                    status: requestedLoadStatus.rawValue,
                    scope: requestedOwner.scope.rawValue,
                    userId: requestedOwner.userId
                ) ?? []
            } else {
                jobs = loadedJobs
            }
        } catch {
            if error.isRequestCancellation
                || Task.isCancelled
                || requestedRevision != loadRevision
                || requestedOwner != ownerFilter
                || requestedStatus != statusFilter {
                return
            }

            errorMessage = error.localizedDescription
        }
    }
}

enum SafetyInspectionListFilter: String, CaseIterable, Identifiable {
    case active
    case planned
    case inProgress = "in_progress"
    case completed
    case completedWithDefects = "completed_with_defects"
    case missed
    case canceled
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .active:
            return "Offen"
        case .planned:
            return "Geplant"
        case .inProgress:
            return "In Bearbeitung"
        case .completed:
            return "Erledigt"
        case .completedWithDefects:
            return "Erledigt mit Mängeln"
        case .missed:
            return "Abgelaufen"
        case .canceled:
            return "Abgebrochen"
        case .all:
            return "Alle Status"
        }
    }

    func matches(_ job: SafetyInspectionJob) -> Bool {
        switch self {
        case .active:
            return ["planned", "in_progress"].contains(job.status)
        case .completed:
            return ["completed", "completed_with_defects"].contains(job.status)
        case .all:
            return true
        default:
            return job.status == rawValue
        }
    }
}

enum SafetyInspectionSortMode: String, CaseIterable, Identifiable {
    case dueDate
    case address
    case status

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dueDate:
            return "Fälligkeit"
        case .address:
            return "Adresse"
        case .status:
            return "Status"
        }
    }
}

extension SafetyInspectionJob {
    func matchesSearch(_ searchText: String) -> Bool {
        let options: String.CompareOptions = [
            .caseInsensitive,
            .diacriticInsensitive
        ]
        let locale = Locale(identifier: "de_DE")
        let terms = searchText
            .folding(options: options, locale: locale)
            .split(whereSeparator: { $0.isWhitespace })

        let text = [
            group.name,
            template.name,
            objectTitle,
            object.location ?? "",
            object.economicUnitIdnum ?? "",
            object.economicUnitName ?? "",
            object.buildingIdnum ?? "",
            object.useUnitIdnum ?? "",
            assignedUser?.displayName ?? "",
            statusLabel
        ]
        .joined(separator: " ")
        .folding(options: options, locale: locale)

        return terms.allSatisfy { text.contains(String($0)) }
    }
}
