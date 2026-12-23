import CoreLocation
import MapKit
import SwiftUI

struct CommissionMapView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var navigation: AppNavigationStore
    @EnvironmentObject private var inspections: SafetyInspectionOfflineStore
    @EnvironmentObject private var locationStore: LocationStore
    @Environment(\.scenePhase) private var scenePhase

    let commissions: [Commission]?
    private let providedSafetyInspections: [SafetyInspectionJob]?
    private let inspectionSelectionLabel: String?
    private let loadsRemoteData: Bool

    @State private var loadedSafetyInspections: [SafetyInspectionJob] = []
    @State private var fallbackCommissions: [Commission] = []
    @State private var displayMode: MapDisplayMode
    @State private var cameraRequest = OrderMapCameraRequest(action: .overview, isAutomatic: true)
    @State private var content = OrderMapContent()
    @State private var errorMessage: String?
    @State private var mapPoints: [MapPoint]
    @State private var selection: OrderMapSelection?
    @State private var completedInspection: SafetyInspectionJob?
    @State private var mapPointsError: String?
    @State private var isLocationAlertPresented = false

    init(
        commissions: [Commission]? = nil,
        safetyInspections: [SafetyInspectionJob]? = nil,
        inspectionSelectionLabel: String? = nil,
        initialDisplayMode: MapDisplayMode = .all,
        initialMapPoints: [MapPoint] = [],
        loadsRemoteData: Bool = true
    ) {
        self.commissions = commissions
        providedSafetyInspections = safetyInspections
        self.inspectionSelectionLabel = inspectionSelectionLabel
        self.loadsRemoteData = loadsRemoteData
        _displayMode = State(initialValue: initialDisplayMode)
        _mapPoints = State(initialValue: initialMapPoints)
    }

    private struct InspectionFilter: Equatable {
        let owner: CommissionOwnerFilter
        let status: SafetyInspectionListFilter
    }

    private var safetyInspections: [SafetyInspectionJob] {
        providedSafetyInspections ?? loadedSafetyInspections
    }

    private var inspectionFilter: InspectionFilter {
        InspectionFilter(
            owner: navigation.safetyInspectionOwnerFilter,
            status: navigation.safetyInspectionStatusFilter
        )
    }

    private var inspectionFilterLabel: String {
        if let inspectionSelectionLabel { return inspectionSelectionLabel }
        let ownerLabel: String
        switch inspectionFilter.owner {
        case .mine:
            ownerLabel = "Meine"
        case .all:
            ownerLabel = "Alle"
        case .user(let userId):
            ownerLabel = safetyInspections.first {
                $0.assignedUser?.id == userId
            }?.assignedUser?.displayName ?? "Ausgewählter Kollege"
        }
        var parts = [ownerLabel, inspectionFilter.status.label]
        let query = navigation.safetyInspectionSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty { parts.append("Suche: \(query)") }
        return parts.joined(separator: " · ")
    }

    private var mapInput: OrderMapInput {
        OrderMapInput(
            commissions: commissions ?? navigation.mapCommissions ?? fallbackCommissions,
            safetyInspections: safetyInspections,
            points: mapPoints,
            mode: displayMode,
            owner: inspectionFilter.owner,
            status: inspectionFilter.status,
            searchText: navigation.safetyInspectionSearchText,
            currentUserId: session.user?.id
        )
    }

    private var showsUserLocation: Bool {
        scenePhase == .active && (
            locationStore.authorizationStatus == .authorizedWhenInUse
                || locationStore.authorizationStatus == .authorizedAlways
        )
    }

    var body: some View {
        ClusteredOrderMapView(
            content: content,
            cameraRequest: cameraRequest,
            showsUserLocation: showsUserLocation,
            apiClient: session.apiClient,
            onLocationUpdate: locationStore.updateFromMap,
            onSelectLocations: { selection = .locations($0) },
            onSelectPoint: { selection = .point($0) }
        )
        .overlay(alignment: .bottomTrailing) {
            VStack(spacing: 12) {
                Button(action: showOwnLocation) {
                    Image(systemName: "location.fill")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Eigenen Standort anzeigen")
                .accessibilityIdentifier("map.userLocation")
                Button {
                    cameraRequest = OrderMapCameraRequest(action: .overview)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Alle Kartenpunkte anzeigen")
                .accessibilityIdentifier("map.overview")
            }
            .font(.title3)
            .buttonStyle(.plain)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding()
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 8) {
                Picker("Karteninhalt", selection: $displayMode) {
                    ForEach(MapDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("map.displayMode")
                HStack(spacing: 16) {
                    if displayMode.showsCommissions {
                        Label("Aufträge: \(content.counts.commissions)", systemImage: "wrench.and.screwdriver.fill")
                            .foregroundStyle(.blue)
                            .accessibilityIdentifier("map.commissionCount")
                    }
                    if displayMode.showsInspections {
                        Label("Prüfungen: \(content.counts.inspections)", systemImage: "checklist")
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("map.inspectionCount")
                    }
                }
                .font(.caption)
                if displayMode.showsInspections {
                    Text("Prüfungen: \(inspectionFilterLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
        }
        .navigationTitle("Karte")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selection, onDismiss: returnAfterCompletion) { selection in
            switch selection {
            case .point(let point):
                MapPointDetailView(point: point)
            case .locations(let locations):
                OrderMapLocationListView(locations: locations) { job in
                    completedInspection = job
                    self.selection = nil
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if displayMode.showsMapPoints, let mapPointsError {
                VStack(spacing: 4) {
                    Text(mapPointsError).font(.caption)
                    Button("Kartenpunkte erneut laden") { Task { await loadMapPoints() } }
                }
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
            }
        }
        .onChange(of: mapInput, initial: true) { _, input in
            content = input.content()
        }
        .task(id: inspectionFilter) {
            if loadsRemoteData { locationStore.requestLocation() }
            async let pointLoad: Void = loadMapPoints()
            async let commissionLoad: Void = loadCommissionsIfNeeded()
            async let inspectionLoad: Void = loadSafetyInspections()
            _ = await (pointLoad, commissionLoad, inspectionLoad)
            guard !Task.isCancelled else { return }
            content = mapInput.content()
            cameraRequest = OrderMapCameraRequest(action: .overview, isAutomatic: true)
        }
        .onChange(of: inspections.revision) { _, _ in
            updateCachedSafetyInspections()
        }
        .onChange(of: displayMode) { _, _ in
            cameraRequest = OrderMapCameraRequest(action: .overview)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && loadsRemoteData { locationStore.requestLocation() }
        }
        .alert("Standortzugriff fehlt", isPresented: $isLocationAlertPresented) {
            Button("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Standortzugriff ist deaktiviert oder eingeschränkt. Du kannst ihn in den iOS-Einstellungen prüfen.")
        }
        .alert(
            "Fehler",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func returnAfterCompletion() {
        guard let job = completedInspection else { return }
        completedInspection = nil
        navigation.returnAfterCompletingInspection(job, in: inspections)
    }

    private func showOwnLocation() {
        if locationStore.authorizationStatus == .denied || locationStore.authorizationStatus == .restricted {
            isLocationAlertPresented = true
            return
        }
        locationStore.requestLocation()
        cameraRequest = OrderMapCameraRequest(action: .userLocation)
    }

    private func loadMapPoints() async {
        guard loadsRemoteData else { return }
        do {
            let loaded = try await session.apiClient.fetchMapPoints(refresh: true)
            guard !Task.isCancelled else { return }
            mapPoints = loaded
            mapPointsError = nil
        } catch {
            guard !error.isRequestCancellation, !Task.isCancelled else { return }
            if (error as? APIError)?.httpStatusCode == 404 { return }
            mapPointsError = "Kartenpunkte konnten nicht aktualisiert werden."
        }
    }

    private func loadCommissionsIfNeeded() async {
        guard loadsRemoteData, commissions == nil, navigation.mapCommissions == nil else { return }
        do {
            let loadedCommissions = try await session.apiClient.fetchCommissions()
            guard !Task.isCancelled else { return }
            fallbackCommissions = loadedCommissions.filter {
                CommissionStatusFilter.activeLocalStatuses.contains($0.localStatus)
            }
        } catch {
            guard !error.isRequestCancellation, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func updateCachedSafetyInspections() {
        guard loadsRemoteData, providedSafetyInspections == nil else { return }
        if let cached = try? inspections.cachedJobs(
            status: inspectionFilter.status.rawValue,
            scope: inspectionFilter.owner.scope.rawValue,
            userId: inspectionFilter.owner.userId
        ) {
            loadedSafetyInspections = cached
        }
    }

    private func loadSafetyInspections() async {
        guard loadsRemoteData, providedSafetyInspections == nil else { return }
        let requestedFilter = inspectionFilter
        loadedSafetyInspections = []
        errorMessage = nil
        updateCachedSafetyInspections()
        do {
            let loadedJobs = try await session.apiClient.fetchSafetyInspections(
                status: requestedFilter.status.rawValue,
                scope: requestedFilter.owner.scope.rawValue,
                userId: requestedFilter.owner.userId
            )
            guard !Task.isCancelled, requestedFilter == inspectionFilter else { return }
            loadedSafetyInspections = loadedJobs
        } catch {
            guard !error.isRequestCancellation, !Task.isCancelled, requestedFilter == inspectionFilter else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private enum OrderMapSelection: Identifiable {
    case point(MapPoint)
    case locations([OrderMapLocation])

    var id: String {
        switch self {
        case .point(let point): return "point:\(point.id)"
        case .locations: return "locations"
        }
    }
}

private struct OrderMapLocationListView: View {
    @Environment(\.dismiss) private var dismiss
    let locations: [OrderMapLocation]
    let onInspectionCompleted: (SafetyInspectionJob) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(locations) { location in
                    Section(location.title) {
                        MapNavigationButton(coordinate: location.coordinate)
                        ForEach(location.commissions) { commission in
                            NavigationLink {
                                CommissionDetailView(commissionId: commission.id)
                            } label: {
                                Label(commission.displayTitle, systemImage: "wrench.and.screwdriver.fill")
                            }
                        }
                        ForEach(location.safetyInspections) { job in
                            NavigationLink {
                                SafetyInspectionDetailView(jobId: job.id, onCompletion: onInspectionCompleted)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(job.template.name).font(.headline)
                                    Text(job.objectTitle).font(.subheadline)
                                    Text(job.statusLabel)
                                        .font(.caption)
                                        .foregroundStyle(job.isOverdue ? Color.red : Color.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Einträge auf der Karte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
    }
}

