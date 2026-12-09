import Foundation
import Testing
import UIKit
@testable import WattNu

@MainActor
struct InspectionCategoryIconTests {
    private let first = SafetyInspectionCategory(id: 1, name: "Pumpen")
    private let second = SafetyInspectionCategory(id: 2, name: "Spielplätze")
    private let baseURL = URL(string: "https://one.example.invalid")!

    private func image(_ color: UIColor) throws -> Data {
        try #require(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }.pngData())
    }

    @Test func iconsAndPlaceholdersAreFetchedOnceAndSurviveReopening() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = InspectionCategoryIconStore(directory: directory)
        store.bind(baseURL: baseURL, userId: 1)
        let data = try image(.green)
        var requests: [Int] = []
        let loader: InspectionCategoryIconStore.IconLoader = { id in
            requests.append(id)
            return id == 1 ? data : Data()
        }
        await store.prepare(categories: [first, second], loadIcon: loader)
        await store.prepare(categories: [first, second], loadIcon: loader)
        let reopened = InspectionCategoryIconStore(directory: directory)
        reopened.bind(baseURL: baseURL, userId: 1)
        await reopened.prepare(categories: [first, second], loadIcon: loader)
        #expect(requests == [1, 2])
        #expect(reopened.icons[1] == data)
        #expect(reopened.icons[2] == Data())
        #expect(reopened.image(for: 1) != nil)
        #expect(reopened.image(for: 2) == nil)
        #expect(reopened.categories == [first, second])
        await reopened.prepare(categories: [SafetyInspectionCategory(id: 3, name: "Türen")], loadIcon: loader)
        #expect(requests == [1, 2, 3])
    }

    @Test func explicitReloadReplacesIconsWhileFailureKeepsThePreviousImage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = InspectionCategoryIconStore(directory: directory)
        store.bind(baseURL: baseURL, userId: 1)
        let initial = try image(.green)
        let updated = try image(.blue)
        await store.prepare(categories: [first, second]) { _ in initial }
        var requests: [Int] = []
        do {
            try await store.reload(categories: [first, second]) { id in
                requests.append(id)
                if id == 1 { throw URLError(.notConnectedToInternet) }
                return updated
            }
            Issue.record("Die fehlgeschlagene Aktualisierung muss gemeldet werden.")
        } catch {
            #expect(!error.localizedDescription.isEmpty)
        }
        #expect(requests == [1, 2])
        #expect(store.icons[1] == initial)
        #expect(store.icons[2] == updated)
        #expect(!store.isReloading)
        try await store.reload(categories: [first, second]) { _ in Data() }
        #expect(store.icons[1] == Data())
        #expect(store.icons[2] == Data())
    }

    @Test func concurrentPreparationSharesTheSameDownload() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = InspectionCategoryIconStore(directory: directory)
        store.bind(baseURL: baseURL, userId: 1)
        var requests = 0
        let loader: InspectionCategoryIconStore.IconLoader = { _ in
            requests += 1
            await Task.yield()
            return Data()
        }
        async let firstLoad: Void = store.prepare(categories: [first], loadIcon: loader)
        async let secondLoad: Void = store.prepare(categories: [first], loadIcon: loader)
        _ = await (firstLoad, secondLoad)
        #expect(requests == 1)
        #expect(store.icons[1] == Data())
    }

    @Test func accountChangesDiscardPendingDownloadsAndKeepCachesSeparate() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = InspectionCategoryIconStore(directory: directory)
        store.bind(baseURL: baseURL, userId: 1)
        await store.prepare(categories: [first]) { _ in
            store.bind(baseURL: baseURL, userId: 2)
            return Data()
        }
        #expect(store.icons.isEmpty)
        await store.prepare(categories: [second]) { _ in Data() }
        store.bind(baseURL: baseURL, userId: 1)
        #expect(store.icons.isEmpty)
        await store.prepare(categories: [first]) { _ in Data() }
        store.bind(baseURL: URL(string: "https://two.example.invalid")!, userId: 1)
        #expect(store.icons.isEmpty)
        store.bind(baseURL: baseURL, userId: 2)
        #expect(store.icons.keys.sorted() == [2])
        store.bind(baseURL: baseURL, userId: nil)
        #expect(store.icons.isEmpty)
        #expect(store.categories.isEmpty)
    }

    @Test func failedOrInvalidDownloadsCanBeRetried() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = InspectionCategoryIconStore(directory: directory)
        store.bind(baseURL: baseURL, userId: 1)
        await store.prepare(categories: [first]) { _ in throw URLError(.notConnectedToInternet) }
        await store.prepare(categories: [first]) { _ in Data("invalid".utf8) }
        #expect(store.icons.isEmpty)
        await store.prepare(categories: [first]) { _ in Data() }
        #expect(store.icons[1] == Data())
    }

    @Test func buildingRoutesKeepTheirCategoryAndLegacyJobsRemainReachable() throws {
        let jobs = try InspectionCategoryLayoutFixtures.jobs()
        let building = InspectionBuildingGroup(id: jobs[0].inspectionBuildingId, jobs: [jobs[0]])
        let route = building.route(scope: "mine", userId: nil, initialStatus: "active", categoryId: 1)
        #expect(route.categoryId == 1)
        #expect(jobs.filter { $0.matchesInspectionCategory(route.categoryId) }.map(\.id) == [1])
        #expect(jobs.filter { $0.matchesInspectionCategory(nil) }.count == 2)
        #expect(jobs.filter { $0.matchesInspectionCategory(0) }.isEmpty)
        let data = try JSONEncoder().encode(jobs[0])
        var payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var template = try #require(payload["template"] as? [String: Any])
        template.removeValue(forKey: "category")
        payload["template"] = template
        let legacy = try JSONDecoder().decode(SafetyInspectionJob.self, from: JSONSerialization.data(withJSONObject: payload))
        #expect(legacy.matchesInspectionCategory(0))
        #expect(!legacy.matchesInspectionCategory(1))
    }
}
