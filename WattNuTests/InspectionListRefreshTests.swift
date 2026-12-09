import Foundation
import Testing
@testable import WattNu

@Suite(.serialized)
@MainActor
struct InspectionListRefreshTests {
    @Test func explicitRefreshWaitsForServerJobsAndUsersInsteadOfReturningCachedValues() async throws {
        try await withClient { client, backend in
            let first = try await client.fetchSafetyInspections()
            #expect(first.first?.object.address == "Prüfstand 1")
            let cached = try await client.fetchSafetyInspections()
            #expect(cached == first)
            #expect(backend.inspectionRequests == 1)

            let refreshed = try await client.fetchSafetyInspections(refresh: true)
            #expect(refreshed.first?.object.address == "Prüfstand 2")
            #expect(backend.inspectionRequests == 2)
            let stored = try await client.fetchSafetyInspections()
            #expect(stored == refreshed)
            #expect(backend.inspectionRequests == 2)

            let firstUsers = try await client.fetchSafetyInspectionUsers(refresh: true)
            let nextUsers = try await client.fetchSafetyInspectionUsers(refresh: true)
            #expect(firstUsers.first?.displayName == "Benutzer Stand 1")
            #expect(nextUsers.first?.displayName == "Benutzer Stand 2")
        }
    }

    @Test func offlineRefreshKeepsStoredJobsAndUsers() async throws {
        try await withClient { client, backend in
            let jobs = try await client.fetchSafetyInspections(refresh: true)
            let users = try await client.fetchSafetyInspectionUsers(refresh: true)
            backend.connectionError = URLError(.notConnectedToInternet)
            let offlineJobs = try await client.fetchSafetyInspections(refresh: true)
            let offlineUsers = try await client.fetchSafetyInspectionUsers(refresh: true)
            #expect(offlineJobs == jobs)
            #expect(offlineUsers == users)
        }
    }

    @Test func recreatingTheTestViewDoesNotResetTheServerData() async throws {
        try await withClient { client, backend in
            let first = try await client.fetchSafetyInspections(refresh: true)
            #expect(first.first?.object.address == "Prüfstand 1")

            _ = ListRefreshLayoutTestView()
            _ = ListRefreshLayoutTestView()

            let refreshed = try await client.fetchSafetyInspections(refresh: true)
            #expect(refreshed.first?.object.address == "Prüfstand 2")
            #expect(backend.inspectionRequests == 2)
        }
    }

    private func withClient(_ action: (APIClient, ListRefreshTestBackend) async throws -> Void) async throws {
        let backend = ListRefreshTestBackend.shared
        backend.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ListRefreshTestURLProtocol.self]
        let networkSession = URLSession(configuration: configuration)
        let baseURL = URL(string: "https://refresh-\(UUID().uuidString.lowercased()).example.invalid")!
        let store = SafetyInspectionOfflineStore()
        store.setActive(false)
        let client = APIClient(baseURL: baseURL, session: networkSession)
        client.accessToken = "test"
        client.safetyInspectionStore = store
        defer {
            store.stop()
            networkSession.invalidateAndCancel()
            backend.reset()
        }
        try store.bind(user: InspectionCategoryLayoutFixtures.user, baseURL: baseURL, token: "test", session: networkSession)
        try await action(client, backend)
    }
}
