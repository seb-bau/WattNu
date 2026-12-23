import Combine
import SwiftUI

enum MainTab: Hashable {
    case commissions
    case safetyInspections
    case inventory
    case times
    case settings
}

@MainActor
final class AppNavigationStore: ObservableObject {
    @Published var selectedTab: MainTab = .commissions
    @Published var commissionPath = NavigationPath()
    @Published var safetyInspectionPath = NavigationPath()
    @Published var inspectionCompletionNotice: UUID?
    @Published var commissionListRevision = 0
    @Published var mapCommissions: [Commission]?

    private let preferences: UserPreferencesStore
    private var preferenceChanges: AnyCancellable?

    init(preferences: UserPreferencesStore = .shared) {
        self.preferences = preferences
        preferenceChanges = preferences.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var safetyInspectionStatusFilter: SafetyInspectionListFilter {
        get { preferences.inspectionStatusFilter }
        set { preferences.inspectionStatusFilter = newValue }
    }

    var safetyInspectionOwnerFilter: CommissionOwnerFilter {
        get { preferences.inspectionOwnerFilter }
        set { preferences.inspectionOwnerFilter = newValue }
    }

    var safetyInspectionSearchText: String {
        get { preferences.values.inspectionSearch }
        set { preferences.values.inspectionSearch = newValue }
    }

    func openCommission(id: Int) {
        selectedTab = .commissions
        commissionPath = NavigationPath()
        commissionPath.append(id)
    }
    
    func returnToCommissionList() {
        selectedTab = .commissions
        commissionPath = NavigationPath()
        commissionListRevision += 1
    }

    func openSafetyInspection(id: Int) {
        selectedTab = .safetyInspections
        safetyInspectionPath = NavigationPath()
        safetyInspectionPath.append(id)
    }

    func returnAfterCompletingInspection(_ job: SafetyInspectionJob, in inspections: SafetyInspectionOfflineStore) {
        guard SafetyInspectionListFilter.completed.matches(job) else { return }

        var path = NavigationPath()
        var categoryId = preferences.values.inspectionCategoryId
        if preferences.inspectionCategoriesAsFolders {
            let folder = job.template.category ?? SafetyInspectionCategory(id: 0, name: "Ohne Kategorie")
            path.append(folder)
            categoryId = folder.id
        }

        let owner = safetyInspectionOwnerFilter
        let scope = owner.scope.rawValue
        let templateId = preferences.values.inspectionTemplateId == job.template.id ? job.template.id : nil
        let statuses = safetyInspectionStatusFilter == .all ? ["active", "all"] : ["active"]
        var remaining: [SafetyInspectionJob] = []
        var seen = Set([job.id])
        for status in statuses {
            let cached = try? inspections.cachedJobs(status: status, scope: scope, userId: owner.userId)
            for other in cached ?? [] where other.isOpenInspection && other.inspectionBuildingId == job.inspectionBuildingId {
                guard other.matchesInspectionCategory(categoryId),
                      templateId == nil || other.template.id == templateId,
                      seen.insert(other.id).inserted else { continue }
                remaining.append(other)
            }
        }
        if !remaining.isEmpty {
            let group = InspectionBuildingGroup(id: job.inspectionBuildingId, jobs: remaining)
            var route = group.route(
                scope: scope, userId: owner.userId, initialStatus: "active",
                templateId: templateId, categoryId: categoryId
            )
            route.opensSingleJob = false
            path.append(route)
        }

        selectedTab = .safetyInspections
        safetyInspectionPath = path
        inspectionCompletionNotice = UUID()
    }
}
