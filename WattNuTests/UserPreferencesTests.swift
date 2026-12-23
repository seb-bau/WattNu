import Foundation
import Testing
@testable import WattNu

@MainActor
struct UserPreferencesTests {
    private func task(_ id: Int, craftId: Int) -> TimeTask {
        TimeTask(id: id, code: "T\(id)", title: "Position", suggestedMinutes: nil, serviceCatalogId: nil, erpIdNum: nil,
                 craftActivity: CraftActivity(id: craftId, erpId: nil, code: "G\(craftId)", name: "Gewerk"), expectedMaterials: nil)
    }

    @Test func filtersSearchesSortAndCraftSelectionsSurviveReopening() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let url = URL(string: "https://one.example.invalid")!
        let store = UserPreferencesStore(defaults: defaults)
        store.activate(baseURL: url, userId: 1)
        #expect(store.commissionSortMode == .oldestFirst)
        #expect(!store.showInspectionVisitActions)
        store.commissionOwnerFilter = .user(42)
        store.commissionStatusFilter = .done
        store.commissionSortMode = .newestFirst
        store.values.commissionSearch = "Heizung"
        store.relatedCommissionVisibility = .all
        store.inspectionOwnerFilter = .all
        store.inspectionStatusFilter = .completedWithDefects
        store.values.inspectionSearch = "Haus 2"
        store.values.inspectionVisit = InspectionVisitFilter.allCases.last!.rawValue
        store.values.inspectionTemplateId = 20
        store.values.lastCraftActivityId = 7
        store.values.lastFreeTimeTaskId = 70
        store.inspectionCategoriesAsFolders = true
        store.expandAllInspectionBlocks = false
        store.showInspectionVisitActions = false

        let reopened = UserPreferencesStore(defaults: defaults)
        reopened.activate(baseURL: url, userId: 1)

        #expect(reopened.values == store.values)
        #expect(reopened.inspectionCategoriesAsFolders)
        #expect(!reopened.expandAllInspectionBlocks)
        #expect(!reopened.showInspectionVisitActions)
        #expect(reopened.commissionOwnerFilter == .user(42))
        #expect(reopened.commissionSortMode == .newestFirst)
        #expect(reopened.relatedCommissionVisibility == .all)
        #expect(reopened.inspectionStatusFilter == .completedWithDefects)
    }

    @Test func accountsServersAndLogoutKeepPreferencesSeparate() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let firstURL = URL(string: "https://one.example.invalid")!
        let secondURL = URL(string: "https://two.example.invalid")!
        let store = UserPreferencesStore(defaults: defaults)
        store.activate(baseURL: firstURL, userId: 1)
        store.commissionSortMode = .newestFirst
        store.values.lastCraftActivityId = 7
        store.relatedCommissionVisibility = .hidden
        store.expandAllInspectionBlocks = false
        store.showInspectionVisitActions = true
        store.activate(baseURL: firstURL, userId: 2)
        #expect(store.expandAllInspectionBlocks)
        #expect(!store.showInspectionVisitActions)
        #expect(store.commissionSortMode == .oldestFirst)
        #expect(store.values.lastCraftActivityId == nil)
        #expect(store.relatedCommissionVisibility == .mine)
        store.values.lastCraftActivityId = 8
        store.activate(baseURL: secondURL, userId: 1)
        #expect(store.values.lastCraftActivityId == nil)
        #expect(store.expandAllInspectionBlocks)
        #expect(!store.showInspectionVisitActions)
        store.activate(baseURL: firstURL, userId: 1)
        #expect(!store.expandAllInspectionBlocks)
        #expect(store.showInspectionVisitActions)
        #expect(store.values.lastCraftActivityId == 7)
        #expect(store.relatedCommissionVisibility == .hidden)
        store.activate(baseURL: firstURL, userId: nil)
        #expect(store.values == SavedUserPreferences())
        store.activate(baseURL: firstURL, userId: 2)
        #expect(store.values.lastCraftActivityId == 8)
    }

    @Test func inspectionNavigationChangesArePersisted() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let url = URL(string: "https://one.example.invalid")!
        let store = UserPreferencesStore(defaults: defaults)
        store.activate(baseURL: url, userId: 1)
        let navigation = AppNavigationStore(preferences: store)
        navigation.safetyInspectionOwnerFilter = .user(3)
        navigation.safetyInspectionStatusFilter = .missed
        navigation.safetyInspectionSearchText = "Innenhof"
        let reopened = UserPreferencesStore(defaults: defaults)
        reopened.activate(baseURL: url, userId: 1)
        #expect(reopened.inspectionOwnerFilter == .user(3))
        #expect(reopened.inspectionStatusFilter == .missed)
        #expect(reopened.values.inspectionSearch == "Innenhof")
    }

    @Test func unknownFilterValuesUseValidDefaults() {
        let store = UserPreferencesStore()
        store.values.commissionOwner = "user:invalid"
        store.values.commissionStatus = "unknown"
        store.values.commissionSort = "unknown"
        store.values.relatedCommissions = "unknown"
        store.values.inspectionOwner = "user:-1"
        store.values.inspectionStatus = "unknown"
        #expect(store.commissionOwnerFilter == .mine)
        #expect(store.commissionStatusFilter == .active)
        #expect(store.commissionSortMode == .oldestFirst)
        #expect(store.relatedCommissionVisibility == .mine)
        #expect(store.inspectionOwnerFilter == .mine)
        #expect(store.inspectionStatusFilter == .active)
    }

    @Test func freeTimeRestoresTheLastTaskAndRespectsAChangedCraft() {
        let store = UserPreferencesStore()
        let tasks = [task(70, craftId: 7), task(71, craftId: 7), task(80, craftId: 8)]
        store.values.lastFreeTimeTaskId = 71
        store.values.lastCraftActivityId = 7
        #expect(store.preferredFreeTimeTask(in: tasks) == 71)
        store.values.lastCraftActivityId = 8
        #expect(store.preferredFreeTimeTask(in: tasks) == 80)
        store.values.lastCraftActivityId = 7
        store.values.lastFreeTimeTaskId = 999
        #expect(store.preferredFreeTimeTask(in: tasks) == nil)
        #expect(store.preferredFreeTimeTask(in: []) == nil)
    }

    @Test(arguments: [false, true])
    func olderSavedPreferencesKeepTheirValuesAndDefaultToOwnRelatedOrders(previousVisibility: Bool) throws {
        var saved = SavedUserPreferences()
        saved.commissionSearch = "Heizung"
        saved.lastCraftActivityId = 7
        let data = try JSONEncoder().encode(saved)
        var payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        payload.removeValue(forKey: "relatedCommissions")
        payload["showNotPresentInspectionAction"] = previousVisibility
        payload.removeValue(forKey: "inspectionCategoriesAsFolders")
        payload.removeValue(forKey: "showInspectionVisitActions")
        let restored = try JSONDecoder().decode(SavedUserPreferences.self, from: JSONSerialization.data(withJSONObject: payload))
        let store = UserPreferencesStore()
        store.values = restored
        #expect(store.values.commissionSearch == "Heizung")
        #expect(store.values.lastCraftActivityId == 7)
        #expect(store.relatedCommissionVisibility == .mine)
        #expect(!store.inspectionCategoriesAsFolders)
        #expect(store.expandAllInspectionBlocks)
        #expect(!store.showInspectionVisitActions)
        let updatedData = try JSONEncoder().encode(restored)
        let updated = try #require(JSONSerialization.jsonObject(with: updatedData) as? [String: Any])
        #expect(!updated.keys.contains("showNotPresentInspectionAction"))
    }
}

