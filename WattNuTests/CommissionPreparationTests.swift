import Combine
import CryptoKit
import Foundation
import Testing
@testable import WattNu

@MainActor
struct CommissionPreparationTests {
    private let baseURL = URL(string: "https://preparation.example.invalid")!
    private let user = AppUser(id: 1, email: "one@example.invalid", displayName: "One", craftsmanErpId: nil, isAdmin: false, isForeman: false)

    private func fixture(dates: [String], cached: Bool = false, queued: Bool = true, oldErrors: Bool = false, infos: [[String: Any]]? = nil, resources: [CommissionOfflineResource] = [], preparationErrors: [String: String] = [:], operations: [CommissionOfflineOperation] = [], preparation: [String]? = nil, preparationRequests: [String: SynchronizationRequest]? = nil, preparationErrorDates: [String: Date]? = nil) throws -> PreparationFixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var snapshot = CommissionOfflineSnapshot()
        snapshot.preparationErrors = preparationErrors
        snapshot.preparationRequests = preparationRequests
        snapshot.preparationErrorDates = preparationErrorDates
        snapshot.operations = operations
        let userData = try CommissionOfflineJSON.object(JSONEncoder().encode(user))
        let parent = "/api/commissions/10"
        snapshot.resources[parent] = CommissionOfflineResource(path: parent, query: [], data: try CommissionOfflineJSON.data(["item": ["id": 10, "local_status": "in_progress", "assigned_user": userData, "can_edit": true, "is_actionable": true, "positions": []]]), fetchedAt: Date())
        if let infos {
            let path = parent + "/infos"
            snapshot.resources[path] = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["items": infos]), fetchedAt: Date())
        }
        for resource in resources { snapshot.resources[resource.key] = resource }
        for date in dates {
            let query = [CommissionOfflineQuery(name: "date", value: date)]
            let key = CommissionOfflineResource.key("/api/my-time", query)
            if cached {
                snapshot.resources[key] = CommissionOfflineResource(path: "/api/my-time", query: query, data: PreparationScenario.dayData(date), fetchedAt: .distantPast)
            }
            if queued { snapshot.preparation.append(key) }
            if oldErrors { snapshot.preparationErrors[key] = "Vorheriger Verbindungsfehler" }
        }
        if let preparation { snapshot.preparation = preparation }
        let account = SHA256.hash(data: Data("\(baseURL.absoluteString)|1".utf8)).map { String(format: "%02x", $0) }.joined()
        let root = directory.appendingPathComponent(account)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: root.appendingPathComponent("state.json"))
        let scenario = PreparationScenario()
        let token = PreparationRegistry.shared.register(scenario)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreparationURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let store = CommissionOfflineStore(storageDirectory: directory, session: session)
        store.setActive(false)
        try store.bind(user: user, baseURL: baseURL, token: token)
        return PreparationFixture(directory: directory, store: store, scenario: scenario, token: token, session: session)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    private func apiClient(_ fixture: PreparationFixture) -> APIClient {
        let client = APIClient(baseURL: baseURL, session: fixture.session)
        client.accessToken = fixture.token
        client.commissionStore = fixture.store
        return client
    }

    private func processInfo(_ id: String, body: String, isUnread: Bool) -> [String: Any] {
        ["id": id, "process_erp_id": 1, "body": body, "author_name": "One", "direction": "office", "created_at": "2026-11-12T08:00:00Z", "version": 1, "state": "synced", "mail_state": "not_required", "is_unread": isUnread]
    }

    @Test(arguments: [false, true])
    func cleanupWaitsForCancelledReadsFromEveryStoreBeforeInvalidatingTheSession(alreadyStopped: Bool) async throws {
        let date = "2026-11-10"
        let key = "/api/my-time?date=" + date
        let fixture = try fixture(dates: [date])
        defer { fixture.close() }
        let reopened = fixture.makeStore()
        reopened.setActive(false)
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        fixture.scenario.hold(key)
        fixture.store.setActive(true)
        reopened.setActive(true)
        try await waitUntil { fixture.scenario.count(key) == 2 && fixture.scenario.hasHeldResponse(key) }
        if alreadyStopped {
            fixture.store.stop()
            reopened.stop()
        }

        await fixture.close().value
        fixture.scenario.release(key)

        #expect(fixture.store.snapshot.resources.isEmpty)
        #expect(reopened.snapshot.resources.isEmpty)
        #expect(PreparationRegistry.shared.scenario(for: fixture.token) == nil)
        #expect(!FileManager.default.fileExists(atPath: fixture.directory.path))
    }

    @Test func mobileConfigReloadsTheCurrentPolicyAndPreservesItOffline() async throws {
        let path = "/api/mobile/config"
        let old = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["password_login_enabled": true, "allow_time_on_completed_commissions": true]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [old])
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["password_login_enabled": true, "allow_time_on_completed_commissions": false]))], for: path)
        let client = apiClient(fixture)
        let updated = try await client.fetchMobileConfig()
        #expect(updated.allowTimeOnCompletedCommissions == false)
        #expect(fixture.scenario.count(path) == 1)
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: path)
        let cached = try await client.fetchMobileConfig()
        #expect(cached.allowTimeOnCompletedCommissions == false)
        #expect(fixture.store.snapshot.resources[path] != nil)
    }

    private func processInfoResponse(_ items: [[String: Any]]) throws -> Data {
        try CommissionOfflineJSON.data(["items": [["path": "/api/commissions/10/infos", "query": [], "status": 200, "payload": ["items": items]]]])
    }

    private func resourceResponse(path: String, query: [CommissionOfflineQuery] = [], status: Int = 200, payload: [String: Any]) throws -> Data {
        try CommissionOfflineJSON.data(["items": [["path": path, "query": query.map { ["name": $0.name, "value": $0.value] }, "status": status, "payload": payload]]])
    }

    private func inventoryItemPayload(_ code: String) -> [String: Any] {
        ["id": 90, "item_number": code, "name": "Schraube", "unit": "Stück", "qr_code_payload": code, "stock_quantity": 10, "reorder_level": 0]
    }

    private func expectMissingInventoryItem(_ code: String, client: APIClient) async throws {
        do {
            _ = try await client.lookupInventory(code: code)
            Issue.record("Ein fehlender Artikel darf nicht als Treffer zurückgegeben werden.")
        } catch APIError.inventoryItemNotFound {
            #expect(APIError.inventoryItemNotFound.localizedDescription == "Kein Artikel gefunden.")
        }
    }

    @Test func missingInventoryLookupIsAnEmptyResultAndTextSearchStillFindsItems() async throws {
        let path = "/api/inventory/lookup"
        let query = [CommissionOfflineQuery(name: "code", value: "Schraube")]
        let key = CommissionOfflineResource.key(path, query)
        let searchPath = "/api/inventory/search"
        let searchQuery = [CommissionOfflineQuery(name: "q", value: "Schraube"), CommissionOfflineQuery(name: "limit", value: "12")]
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        fixture.scenario.setReplies([
            .response(200, try resourceResponse(path: path, query: query, status: 404, payload: [:])),
            .response(200, try resourceResponse(path: searchPath, query: searchQuery, payload: ["items": [inventoryItemPayload("A-90")]])),
        ], for: "/api/mobile/offline-data")
        let client = apiClient(fixture)
        try await expectMissingInventoryItem("Schraube", client: client)
        let items = try await client.searchInventory(query: "Schraube")
        #expect(items.map(\.id) == [90])
        try await expectMissingInventoryItem("Schraube", client: client)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 2)
        #expect(fixture.store.snapshot.resources[key] != nil)
        #expect(fixture.store.snapshot.preparation.isEmpty)
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        #expect(fixture.store.preparationIssues.isEmpty)
        fixture.store.setActive(true)
        await Task.yield()
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 2)
    }

    @Test func authoritativeInventoryLookupMissReplacesAStaleHitAndAllowsALaterMatch() async throws {
        let path = "/api/inventory/lookup"
        let query = [CommissionOfflineQuery(name: "code", value: "A-90")]
        let key = CommissionOfflineResource.key(path, query)
        let payload = ["item": inventoryItemPayload("A-90")]
        let cached = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(payload), fetchedAt: .distantPast)
        let fixture = try fixture(dates: [], resources: [cached])
        defer { fixture.close() }
        fixture.scenario.setReplies([
            .response(200, try resourceResponse(path: path, query: query, status: 404, payload: [:])),
            .response(200, try resourceResponse(path: path, query: query, payload: payload)),
        ], for: "/api/mobile/offline-data")
        let queryItems = [URLQueryItem(name: "code", value: "A-90")]
        _ = try await fixture.store.execute(path: path, method: "GET", queryItems: queryItems, body: nil, contentType: nil, accept: "application/json", refreshBeforeReturning: true)
        let client = apiClient(fixture)
        try await expectMissingInventoryItem("A-90", client: client)
        #expect(fixture.store.snapshot.preparation.isEmpty)
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        _ = try await fixture.store.execute(path: path, method: "GET", queryItems: queryItems, body: nil, contentType: nil, accept: "application/json", refreshBeforeReturning: true)
        #expect(try await client.lookupInventory(code: "A-90").id == 90)
        #expect(fixture.store.snapshot.resources[key] != nil)
    }

    @Test func aDirectInventoryLookupAlsoReportsANormalMissingItem() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = APIClient(baseURL: baseURL, session: fixture.session)
        client.accessToken = fixture.token
        let key = "/api/inventory/lookup?code=missing"
        fixture.scenario.setReplies([.response(404, Data("{}".utf8))], for: key)
        try await expectMissingInventoryItem("missing", client: client)
        #expect(fixture.scenario.count(key) == 1)
        #expect(fixture.store.preparationIssues.isEmpty)
    }

    @Test func aMissingBatchEndpointIsNotAnInventoryLookupMiss() async throws {
        let path = "/api/inventory/lookup"
        let key = path + "?code=missing"
        let batch = "/api/mobile/offline-data"
        let fixture = try fixture(dates: [], preparation: [key])
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(404, Data("{}".utf8))], for: batch)
        do {
            _ = try await apiClient(fixture).lookupInventory(code: "missing")
            Issue.record("Ein fehlender Sammel-Endpunkt muss als Serverfehler erhalten bleiben.")
        } catch APIError.serverStatus(let status, _) {
            #expect(status == 404)
        }
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparationErrors[key] != nil }
        #expect(fixture.store.snapshot.preparation.contains(key))
        #expect(fixture.store.snapshot.preparationRequests?[key]?.method == "POST")
        #expect(fixture.store.snapshot.preparationRequests?[key]?.path == batch)
        #expect(fixture.store.snapshot.preparationRequests?[key]?.httpStatus == 404)
        #expect(fixture.store.snapshot.resources[key] == nil)
    }

    @Test(arguments: [false, true])
    func storedInventoryLookupMissesAreRemovedAcrossRestartsWithoutChangingWrites(legacy: Bool) async throws {
        let path = "/api/inventory/lookup"
        let query = [CommissionOfflineQuery(name: "code", value: "missing")]
        let key = CommissionOfflineResource.key(path, query)
        let serverFailure = path + "?code=server-error"
        let batchFailure = path + "?code=batch-error"
        let unrelated = "/api/time-tasks"
        let errors = [key: legacy ? "Die Daten konnten nicht geladen werden (404)." : "Kein Treffer.", serverFailure: "Server nicht verfügbar.", batchFailure: "Sammelabruf nicht verfügbar.", unrelated: "404"]
        var requests = [
            serverFailure: try #require(SynchronizationRequest(method: "GET", path: path, httpStatus: 500)),
            batchFailure: try #require(SynchronizationRequest(method: "POST", path: "/api/mobile/offline-data", httpStatus: 404)),
        ]
        if !legacy { requests[key] = try #require(SynchronizationRequest(method: "GET", path: path, httpStatus: 404)) }
        var operation = CommissionOfflineOperation(path: "/api/commissions/10/complete", method: "POST", body: Data("{\"completed\":true}".utf8), contentType: "application/json", bodyFilename: nil, localResponse: Data("{}".utf8), localID: -1, createdAt: Date())
        operation.scopedDependencies = true
        operation.blocked = true
        operation.error = "Der Serverstand wurde zwischenzeitlich geändert."
        operation.errorDetails = Data("{\"code\":\"conflict\"}".utf8)
        operation.httpStatus = 409
        let cached = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(["item": inventoryItemPayload("missing")]), fetchedAt: .distantPast)
        let dates = Dictionary(uniqueKeysWithValues: errors.keys.map { ($0, Date()) })
        let fixture = try fixture(dates: [], resources: [cached], preparationErrors: errors, operations: [operation], preparationRequests: requests, preparationErrorDates: dates)
        defer { fixture.close() }
        #expect(fixture.store.snapshot.preparationErrors[key] == nil)
        #expect(fixture.store.snapshot.preparationErrorDates?[key] == nil)
        #expect(fixture.store.snapshot.preparationRequests?[key] == nil)
        #expect(fixture.store.snapshot.resources[key] == nil)
        #expect(Set(fixture.store.snapshot.preparation) == Set([serverFailure, batchFailure, unrelated]))
        #expect(fixture.store.snapshot.preparationErrors.count == 3)
        #expect(fixture.store.snapshot.operations.first?.id == operation.id)
        #expect(fixture.store.snapshot.operations.first?.body == operation.body)
        #expect(fixture.store.snapshot.operations.first?.blocked == true)
        #expect(fixture.store.snapshot.operations.first?.errorCode == "conflict")
        #expect(!fixture.store.preparationIssues.contains { $0.id == key })
        let reopened = fixture.makeStore()
        reopened.setActive(false)
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        #expect(reopened.snapshot.preparationErrors == fixture.store.snapshot.preparationErrors)
        #expect(!reopened.snapshot.preparation.contains(key))
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)
    }

    @Test func recheckingAnOlderLookupErrorClearsItsPublishedReport() async throws {
        let path = "/api/inventory/lookup"
        let query = [CommissionOfflineQuery(name: "code", value: "missing")]
        let key = CommissionOfflineResource.key(path, query)
        let fixture = try fixture(dates: [], preparationErrors: [key: "Alter Ladefehler ohne HTTP-Status"])
        defer { fixture.close() }
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let reporter = SynchronizationReporter(defaults: defaults)
        var counts: [Int] = []
        let original = SynchronizationReport(deviceID: "device", appVersion: "1", appBuild: "1", entries: fixture.store.preparationIssues.map(SynchronizationReportEntry.init(issue:)))
        await reporter.sendIfNeeded(original, baseURL: baseURL, userID: user.id) { counts.append($0.totalEntries) }
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, query: query, status: 404, payload: [:]))], for: "/api/mobile/offline-data")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparation.isEmpty }
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        #expect(fixture.store.snapshot.preparationRequests?.isEmpty != false)
        let cleared = SynchronizationReport(deviceID: "device", appVersion: "1", appBuild: "1", entries: fixture.store.preparationIssues.map(SynchronizationReportEntry.init(issue:)))
        await reporter.sendIfNeeded(cleared, baseURL: baseURL, userID: user.id) { counts.append($0.totalEntries) }
        #expect(counts == [1, 0])
        fixture.store.setActive(false)
        fixture.store.setActive(true)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
        let reopened = fixture.makeStore()
        reopened.setActive(false)
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        #expect(reopened.snapshot.preparation.isEmpty)
        #expect(reopened.preparationIssues.isEmpty)
        let client = apiClient(fixture)
        client.commissionStore = reopened
        try await expectMissingInventoryItem("missing", client: client)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
    }

    @Test(arguments: [500, 503])
    func actualInventoryLookupFailuresRemainVisible(status: Int) async throws {
        let path = "/api/inventory/lookup"
        let query = [CommissionOfflineQuery(name: "code", value: "missing")]
        let key = CommissionOfflineResource.key(path, query)
        let fixture = try fixture(dates: [], preparation: [key])
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, query: query, status: status, payload: ["message": "Lagerdaten nicht erreichbar."]))], for: "/api/mobile/offline-data")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparationErrors[key] != nil }
        #expect(fixture.store.snapshot.preparation.contains(key))
        #expect(fixture.store.snapshot.preparationRequests?[key]?.httpStatus == status)
        #expect(fixture.store.preparationIssues.count == 1)
        #expect(fixture.store.snapshot.resources[key] == nil)
    }

    private func photo(_ id: Int, context: String) -> [String: Any] {
        ["id": id, "commission_id": 10, "source": "erp", "context": context, "external_entity_name": "Building", "original_filename": "foto.jpg", "mime_type": "image/jpeg", "size_bytes": 5, "content_path": "/api/commissions/10/photos/\(id)/content", "thumbnail_path": "/api/commissions/10/photos/\(id)/thumbnail"]
    }

    private func listCommission(_ id: Int, ownerID: Int = 1, status: String = "waiting_for_acceptance") throws -> [String: Any] {
        var owner = try CommissionOfflineJSON.object(JSONEncoder().encode(user))
        owner["id"] = ownerID
        return ["id": id, "local_status": status, "assigned_user": owner, "positions": [], "can_edit": true, "is_actionable": true]
    }

    private func listResource(_ items: [[String: Any]], scope: String = "all", status: String? = nil, ownerID: Int? = nil, fetchedAt: Date = Date()) throws -> CommissionOfflineResource {
        var query = [CommissionOfflineQuery(name: "scope", value: scope)]
        if let status { query.append(CommissionOfflineQuery(name: "status", value: status)) }
        if let ownerID { query.append(CommissionOfflineQuery(name: "user_id", value: String(ownerID))) }
        return CommissionOfflineResource(path: "/api/commissions", query: query, data: try CommissionOfflineJSON.data(["items": items]), fetchedAt: fetchedAt)
    }

    private func missingCommissionResponse(_ id: Int) throws -> Data {
        try CommissionOfflineJSON.data(["items": [["path": "/api/commissions/\(id)", "query": [], "status": 404, "payload": ["message": "Auftrag nicht gefunden."]]]])
    }

    private func expectMissingCommission(_ id: Int, client: APIClient) async throws {
        do {
            _ = try await client.fetchCommission(id: id, refresh: true)
            Issue.record("Ein nicht mehr verfügbarer Auftrag darf nicht aus dem Cache wiederhergestellt werden.")
        } catch APIError.serverStatus(let status, _) {
            #expect(status == 404)
        }
    }

    @Test func mapPointLogosArePreparedAsBinaryAndRemainAvailableOffline() async throws {
        let path = "/api/map-points"
        let logoPath = "/api/map-points/7/logo/abc"
        let point: [String: Any] = ["id": 7, "title": "Ladestation", "latitude": 51.614, "longitude": 7.529, "logo_path": logoPath]
        let resource = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["items": [point]]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource], preparation: [logoPath])
        defer { fixture.close() }
        let logoData = Data("Gespeichertes Logo".utf8)
        fixture.scenario.setReplies([.response(200, logoData)], for: logoPath)
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.media[logoPath] != nil }
        fixture.store.setActive(false)
        #expect(fixture.scenario.count(logoPath) == 1)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)
        #expect(fixture.store.snapshot.preparationErrors[logoPath] == nil)

        let client = apiClient(fixture)
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: "/api/mobile/offline-data")
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: logoPath)
        let cachedPoints = try await client.fetchMapPoints(refresh: true)
        #expect(cachedPoints.first?.title == "Ladestation")
        let cachedLogo = try await client.downloadMapPointLogo(path: logoPath)
        #expect(cachedLogo == logoData)
        #expect(fixture.scenario.count(logoPath) == 1)
    }

    @Test func switchingToAColleagueWaitsForTheServerInsteadOfReturningAnEmptyFallback() async throws {
        let mine = try listResource([listCommission(10)], scope: "mine", status: "active")
        let fixture = try fixture(dates: [], resources: [mine])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let query = [CommissionOfflineQuery(name: "scope", value: "all"), CommissionOfflineQuery(name: "status", value: "active"), CommissionOfflineQuery(name: "user_id", value: "2")]
        let resource = try listResource([listCommission(20, ownerID: 2, status: "open")], status: "active", ownerID: 2)
        let payload = try CommissionOfflineJSON.object(resource.data)
        let path = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: "/api/commissions", query: query, payload: payload))], for: path)
        fixture.scenario.hold(path)
        var completed = false
        let task = Task {
            let items = try await client.fetchCommissions(scope: .all, status: .active, userId: 2, refresh: true)
            completed = true
            return items
        }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        #expect(!completed)
        fixture.scenario.release(path)
        let items = try await task.value
        #expect(items.map(\.id) == [20])
        #expect(items.first?.assignedUser?.id == 2)
        #expect(fixture.scenario.count(path) == 1)
    }

    @Test func aNewerCompleteListOverridesAnOlderStatusCacheAndStaleDetails() throws {
        let deleted = try listCommission(8)
        let surviving = try listCommission(80)
        let old = Date().addingTimeInterval(-3600)
        let waiting = try listResource([deleted, surviving], scope: "mine", status: "waiting_for_acceptance", fetchedAt: old)
        let complete = try listResource([surviving], scope: "mine")
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": deleted]), fetchedAt: old)
        let fixture = try fixture(dates: [], resources: [waiting, complete, detail])
        defer { fixture.close() }
        #expect(try fixture.store.cachedCommissions(scope: .mine, status: .waitingForAcceptance, userId: nil)?.map(\.id) == [80])
        #expect(try fixture.store.cachedCommissions(scope: .mine, status: .all, userId: nil)?.map(\.id) == [80])
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)
    }

    @Test func aNewerEmptyCompleteListAlsoInvalidatesAnOlderStatusCache() throws {
        let waiting = try listResource([listCommission(8)], scope: "mine", status: "waiting_for_acceptance", fetchedAt: .distantPast)
        let complete = try listResource([], scope: "mine")
        let fixture = try fixture(dates: [], resources: [waiting, complete])
        defer { fixture.close() }
        let cached = try fixture.store.cachedCommissions(scope: .mine, status: .waitingForAcceptance, userId: nil)
        #expect(cached != nil)
        #expect(cached?.isEmpty == true)
    }

    @Test func aColleagueCacheDoesNotReplaceAnotherColleaguesResults() throws {
        let first = try listResource([listCommission(20, ownerID: 2)], ownerID: 2, fetchedAt: .distantPast)
        let second = try listResource([], ownerID: 3)
        let fixture = try fixture(dates: [], resources: [first, second])
        defer { fixture.close() }
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: 2)?.map(\.id) == [20])
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: 3)?.isEmpty == true)
    }

    @Test func confirmed404RemovesAnOrderFromEveryCacheAndPreparationQueueAcrossRestart() async throws {
        let deleted = try listCommission(8)
        let surviving = try listCommission(80)
        let waiting = try listResource([deleted, surviving], scope: "mine", status: "waiting_for_acceptance")
        let complete = try listResource([deleted, surviving])
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": deleted]), fetchedAt: Date())
        let other = CommissionOfflineResource(path: "/api/commissions/80", query: [], data: try CommissionOfflineJSON.data(["item": surviving]), fetchedAt: Date())
        let photos = CommissionOfflineResource(path: "/api/commissions/8/photos", query: [], data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: Date())
        let errors = ["/api/commissions/8": "404", "/api/commissions/8/photos": "404", "/api/commissions/8/time": "404"]
        let fixture = try fixture(dates: [], resources: [waiting, complete, detail, other, photos], preparationErrors: errors)
        defer { fixture.close() }
        let client = apiClient(fixture)
        fixture.scenario.setReplies([.response(200, try missingCommissionResponse(8))], for: "/api/mobile/offline-data")
        try await expectMissingCommission(8, client: client)
        #expect(fixture.store.snapshot.unavailableCommissionIDs == [8])
        #expect(fixture.store.snapshot.resources["/api/commissions/8"] == nil)
        #expect(fixture.store.snapshot.resources["/api/commissions/8/photos"] == nil)
        #expect(fixture.store.snapshot.resources["/api/commissions/80"] != nil)
        #expect(fixture.store.snapshot.preparation.isEmpty)
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        #expect(try fixture.store.cachedCommissions(scope: .mine, status: .waitingForAcceptance, userId: nil)?.map(\.id) == [80])
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: nil)?.map(\.id) == [80])
        try await expectMissingCommission(8, client: client)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)

        let reopened = fixture.makeStore()
        reopened.setActive(false)
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        defer { reopened.stop() }
        #expect(reopened.snapshot.unavailableCommissionIDs == [8])
        #expect(reopened.snapshot.preparationErrors.isEmpty)
        #expect(try reopened.cachedCommissions(scope: .mine, status: .waitingForAcceptance, userId: nil)?.map(\.id) == [80])
    }

    @Test func unavailableOrdersKeepUnsentTimeBookingsAndPhotoBytes() async throws {
        let item = try listCommission(8)
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": item]), fetchedAt: Date())
        let complete = try listResource([item])
        let fixture = try fixture(dates: [], resources: [detail, complete])
        defer { fixture.close() }
        let client = apiClient(fixture)
        _ = try await fixture.store.execute(path: "/api/commissions/8/time", method: "POST", body: CommissionOfflineJSON.data(["minutes": 60, "service_date": "2026-11-16"]), contentType: "application/json", accept: "application/json")
        let bytes = Data("Noch nicht übertragenes Foto".utf8)
        let photo = try await client.uploadCommissionPhoto(commissionId: 8, imageData: bytes, caption: "Vorgemerkt")
        let operations = fixture.store.snapshot.operations
        fixture.scenario.setReplies([.response(200, try missingCommissionResponse(8))], for: "/api/mobile/offline-data")
        try await expectMissingCommission(8, client: client)
        #expect(fixture.store.snapshot.operations.map(\.id) == operations.map(\.id))
        #expect(fixture.store.snapshot.operations.map(\.body) == operations.map(\.body))
        #expect(try await client.downloadCommissionPhoto(path: photo.item.contentPath) == bytes)
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: nil)?.isEmpty == true)
    }

    @Test func old404PreparationErrorsClearAutomaticallyWithoutAnotherRetryLoop() async throws {
        let errors = ["/api/commissions/8": "404", "/api/commissions/8/photos": "404", "/api/commissions/8/time": "404"]
        let fixture = try fixture(dates: [], preparationErrors: errors)
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(200, try missingCommissionResponse(8))], for: "/api/mobile/offline-data")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparation.isEmpty }
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        #expect(fixture.store.snapshot.unavailableCommissionIDs == [8])
        fixture.store.setActive(false)
        fixture.store.setActive(true)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
    }

    @Test(arguments: [403, 500])
    func temporaryOrPermissionErrorsDoNotEraseCachedOrders(status: Int) async throws {
        let item = try listCommission(8)
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": item]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [detail])
        defer { fixture.close() }
        let data = try CommissionOfflineJSON.data(["items": [["path": detail.path, "query": [], "status": status, "payload": ["message": "Vorübergehend nicht verfügbar."]]]])
        fixture.scenario.setReplies([.response(200, data)], for: "/api/mobile/offline-data")
        let cached = try await apiClient(fixture).fetchCommission(id: 8, refresh: true)
        #expect(cached.id == 8)
        #expect(fixture.store.snapshot.unavailableCommissionIDs?.contains(8) != true)
        #expect(fixture.store.snapshot.resources[detail.path] != nil)
    }

    @Test func aMissingPhotoEndpointDoesNotDeclareTheWholeOrderDeleted() async throws {
        let item = try listCommission(8)
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": item]), fetchedAt: Date())
        let photos = CommissionOfflineResource(path: detail.path + "/photos", query: [], data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [detail, photos])
        defer { fixture.close() }
        let data = try CommissionOfflineJSON.data(["items": [["path": photos.path, "query": [], "status": 404, "payload": ["message": "Fotos nicht gefunden."]]]])
        fixture.scenario.setReplies([.response(200, data)], for: "/api/mobile/offline-data")
        _ = try await apiClient(fixture).fetchCommissionPhotos(commissionId: 8, refresh: true)
        #expect(fixture.store.snapshot.unavailableCommissionIDs?.contains(8) != true)
        #expect(fixture.store.snapshot.resources[detail.path] != nil)
        #expect(fixture.store.snapshot.preparationErrors[photos.path] == nil)
        #expect(fixture.store.snapshot.suspendedPreparationKeys?.contains(photos.path) == true)
    }

    @Test(arguments: [403, 404, 410])
    func unavailableParentReportedByAChildClearsRefreshErrorsButPreservesBookings(status: Int) async throws {
        let item = try listCommission(8)
        let parent = "/api/commissions/8"
        let detail = CommissionOfflineResource(path: parent, query: [], data: try CommissionOfflineJSON.data(["item": item]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [detail, listResource([item])], preparationErrors: [parent + "/time": "404", parent + "/photos": "403"])
        defer { fixture.close() }
        _ = try await fixture.store.execute(path: parent + "/time", method: "POST", body: CommissionOfflineJSON.data(["minutes": 60, "service_date": "2026-11-16"]), contentType: "application/json", accept: "application/json")
        _ = try await fixture.store.execute(path: parent + "/infos/read", method: "POST", body: CommissionOfflineJSON.data(["items": [["id": "read", "version": 1]]]), contentType: "application/json", accept: "application/json")
        let booking = try #require(fixture.store.snapshot.operations.first { $0.path.hasSuffix("/time") })
        let response = try CommissionOfflineJSON.data(["items": [["path": parent + "/photos", "query": [], "status": status, "payload": ["code": "commission_unavailable", "message": "Nicht mehr zugänglich."]]]])
        fixture.scenario.setReplies([.response(200, response)], for: "/api/mobile/offline-data")
        do {
            _ = try await apiClient(fixture).fetchCommissionPhotos(commissionId: 8, refresh: true)
            Issue.record("Der Auftrag ist nicht mehr zugänglich.")
        } catch APIError.serverStatus(let status, _) {
            #expect(status == 404)
        }
        #expect(fixture.store.snapshot.unavailableCommissionIDs == [8])
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        #expect(fixture.store.snapshot.preparation.isEmpty)
        #expect(fixture.store.snapshot.operations.map(\.id) == [booking.id])
        #expect(fixture.store.snapshot.operations.first?.body == booking.body)
        #expect(fixture.store.snapshot.operations.first?.errorCode == "commission_unavailable")
    }

    @Test(arguments: [403, 404, 410])
    func unavailableMediaStopsAutomaticRetriesAcrossRestart(status: Int) async throws {
        let media = "/api/commissions/10/photos/50/thumbnail"
        let fixture = try fixture(dates: [], preparationErrors: [media: "Vorheriger Ladefehler"])
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(status, Data())], for: media)
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: "/api/commissions/10", payload: ["item": listCommission(10)]))], for: "/api/mobile/offline-data")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparation.isEmpty }
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
        #expect(fixture.store.snapshot.suspendedPreparationKeys?.contains(media) == true)
        #expect(fixture.store.snapshot.resources["/api/commissions/10"] != nil)
        let reopened = fixture.makeStore()
        reopened.setActive(false)
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        defer { reopened.stop() }
        #expect(reopened.snapshot.suspendedPreparationKeys?.contains(media) == true)
        reopened.setActive(true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.scenario.count(media) == 1)
        #expect(reopened.preparationIssues.isEmpty)
    }

    @Test func anExplicitSuccessfulRefreshRestoresASuspendedResource() async throws {
        let path = "/api/commissions/10/photos"
        let old = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [old])
        defer { fixture.close() }
        let response = try CommissionOfflineJSON.data(["items": [["path": path, "query": [], "status": 403, "payload": ["code": "resource_unavailable"]]]])
        fixture.scenario.setReplies([.response(200, response)], for: "/api/mobile/offline-data")
        let client = apiClient(fixture)
        _ = try await client.fetchCommissionPhotos(commissionId: 10, refresh: true)
        #expect(fixture.store.snapshot.suspendedPreparationKeys?.contains(path) == true)
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, payload: ["items": [photo(50, context: "order")]]))], for: "/api/mobile/offline-data")
        let restored = try await client.fetchCommissionPhotos(commissionId: 10, refresh: true)
        #expect(restored.map(\.id) == [50])
        #expect(fixture.store.snapshot.suspendedPreparationKeys?.contains(path) != true)
        #expect(fixture.store.preparationIssues.isEmpty)
    }

    @Test func refreshFailuresAreGroupedByOrderWithAnIdentifierAndTime() async throws {
        let paths = ["/api/commissions/10/time", "/api/commissions/10/materials"]
        let fixture = try fixture(dates: [], preparationErrors: Dictionary(uniqueKeysWithValues: paths.map { ($0, "Alter Fehler") }))
        defer { fixture.close() }
        let response = try CommissionOfflineJSON.data(["items": paths.map { ["path": $0, "query": [], "status": 503, "payload": ["message": "Vorübergehender Serverfehler"]] as [String: Any] }])
        fixture.scenario.setReplies([.response(200, response)], for: "/api/mobile/offline-data")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparationErrorDates?.count == 2 }
        let issues = fixture.store.preparationIssues
        #expect(issues.count == 1)
        let issue = try #require(issues.first)
        #expect(issue.entityID == 10)
        #expect(issue.paths.count == 2)
        #expect(issue.createdAt != nil)
        let entry = SynchronizationReportEntry(issue: issue)
        #expect(entry.entityID == 10)
        #expect(entry.createdAt != nil)
        #expect(fixture.store.snapshot.suspendedPreparationKeys?.isEmpty != false)
    }

    @Test func canceledOrdersRemainAvailableInAllStatusAndTheirOwnFilter() throws {
        let resource = try listResource([listCommission(8, status: "canceled"), listCommission(10, status: "open")], scope: "mine")
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        #expect(try fixture.store.cachedCommissions(scope: .mine, status: .all, userId: nil)?.map(\.id) == [8, 10])
        #expect(try fixture.store.cachedCommissions(scope: .mine, status: .canceled, userId: nil)?.map(\.id) == [8])
        #expect(try fixture.store.cachedCommissions(scope: .mine, status: .active, userId: nil)?.map(\.id) == [10])
        #expect(CommissionStatusFilter.canceled.apiFilter == .canceled)
        #expect(CommissionStatusFilter.canceled.label == "Storniert")
    }

    @Test(arguments: [true, false])
    func anOlderBadgeResponseCannotUndoReadsOrAnAccountReset(reset: Bool) async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let path = "/api/process-infos/unread"
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["total": 1, "by_commission": ["10": 1]]))], for: path)
        fixture.scenario.hold(path)
        let store = ProcessInfoStore()
        let task = Task { await store.refresh(apiClient: apiClient(fixture)) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        if reset { store.reset() }
        else { store.apply(ProcessInfoUnreadSummary(total: 0, byCommission: [:])) }
        fixture.scenario.release(path)
        await task.value
        #expect(store.unreadTotal == 0)
        #expect(store.unreadByCommission.isEmpty)
    }

    @Test func readAllWaitsForServerConfirmationAndSuspendsBadgePolling() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let path = "/api/process-infos/read-all"
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["summary": ["total": 0, "by_commission": ["10": 0]], "read_items": [["id": "office", "version": 2]]]))], for: path)
        fixture.scenario.hold(path)
        let client = apiClient(fixture)
        let store = ProcessInfoStore()
        store.apply(ProcessInfoUnreadSummary(total: 2, byCommission: ["10": 2]))
        let task = Task { try await store.markAllRead(apiClient: client) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        #expect(store.unreadTotal == 2)
        #expect(store.isMarkingAllRead)
        await store.refresh(apiClient: client)
        #expect(fixture.scenario.count("/api/process-infos/unread") == 0)
        fixture.scenario.release(path)
        let response = try await task.value
        #expect(response.readItems.first?.id == "office")
        #expect(response.readItems.first?.version == 2)
        #expect(store.unreadTotal == 0)
        #expect(store.unreadCount(commissionId: 10) == 0)
        #expect(!store.isMarkingAllRead)
        #expect(fixture.store.snapshot.operations.isEmpty)
    }

    @Test(arguments: [0, 404, 500])
    func aFailedReadAllDoesNotClearTheBadgeOrQueueItOffline(status: Int) async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let path = "/api/process-infos/read-all"
        let reply: PreparationReply = status == 0 ? .failure(.notConnectedToInternet) : .response(status, Data("{}".utf8))
        fixture.scenario.setReplies([reply], for: path)
        let store = ProcessInfoStore()
        store.apply(ProcessInfoUnreadSummary(total: 2, byCommission: ["10": 2]))
        do {
            _ = try await store.markAllRead(apiClient: apiClient(fixture))
            Issue.record("Ein fehlgeschlagener Reset muss einen Fehler melden.")
        } catch {
            #expect(store.unreadTotal == 2)
            #expect(store.unreadCount(commissionId: 10) == 2)
            #expect(!store.isMarkingAllRead)
            #expect(fixture.store.snapshot.operations.isEmpty)
        }
    }

    @Test(arguments: ["logout", "token", "backend"])
    func aReadAllResponseCannotAffectAChangedSession(change: String) async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let path = "/api/process-infos/read-all"
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["summary": ["total": 0, "by_commission": [:]], "read_items": []]))], for: path)
        fixture.scenario.hold(path)
        let client = apiClient(fixture)
        let store = ProcessInfoStore()
        store.apply(ProcessInfoUnreadSummary(total: 2, byCommission: ["10": 2]))
        let task = Task { try await store.markAllRead(apiClient: client) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        if change == "logout" { store.reset() }
        else if change == "token" { client.accessToken = "changed" }
        else { client.baseURL = URL(string: "https://other.example.invalid")! }
        fixture.scenario.release(path)
        do {
            _ = try await task.value
            Issue.record("Eine Antwort aus einer früheren Sitzung darf nicht angewendet werden.")
        } catch is CancellationError {
            #expect(store.unreadTotal == (change == "logout" ? 0 : 2))
            #expect(!store.isMarkingAllRead)
        }
    }

    @Test(arguments: [false, true])
    func olderPollingAndReadReceiptsCannotRestoreTheBadgeAfterReadAll(readReceipt: Bool) async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        client.commissionStore = nil
        let oldPath = readReceipt ? "/api/commissions/10/infos/read" : "/api/process-infos/unread"
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["total": 1, "by_commission": ["10": 1]]))], for: oldPath)
        fixture.scenario.hold(oldPath)
        let store = ProcessInfoStore()
        let oldTask = Task {
            if readReceipt {
                try await store.markRead(commissionId: 10, items: [ProcessInfoVisibleItem(id: "office", version: 1)], apiClient: client)
            } else {
                await store.refresh(apiClient: client)
            }
        }
        defer { oldTask.cancel(); fixture.scenario.release(oldPath) }
        try await waitUntil { fixture.scenario.hasHeldResponse(oldPath) }
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["summary": ["total": 0, "by_commission": [:]], "read_items": []]))], for: "/api/process-infos/read-all")
        _ = try await store.markAllRead(apiClient: client)
        fixture.scenario.release(oldPath)
        try await oldTask.value
        #expect(store.unreadTotal == 0)
        #expect(store.unreadByCommission.isEmpty)
    }

    @Test func readAllKeepsNewlyArrivedInfosInTheReturnedServerCount() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(200, try CommissionOfflineJSON.data(["summary": ["total": 1, "by_commission": ["10": 1]], "read_items": [["id": "office", "version": 1]]]))], for: "/api/process-infos/read-all")
        let store = ProcessInfoStore()
        _ = try await store.markAllRead(apiClient: apiClient(fixture))
        #expect(store.unreadTotal == 1)
        #expect(store.unreadCount(commissionId: 10) == 1)
    }

    @Test func bulkReadConfirmationsPreserveNewerVersionsBookingsAndPhotoFiles() async throws {
        let shared = processInfo("shared", body: "Alte Zusatzinfo", isUnread: true)
        var newer = processInfo("newer", body: "Geänderte Zusatzinfo", isUnread: true)
        newer["version"] = 2
        let untouched = processInfo("untouched", body: "Neue Zusatzinfo", isUnread: true)
        let sharedPath = "/api/commissions/20/infos"
        let resource = CommissionOfflineResource(path: sharedPath, query: [], data: try CommissionOfflineJSON.data(["items": [shared]]), fetchedAt: Date())
        let booking = CommissionOfflineOperation(path: "/api/commissions/10/time", method: "POST", body: try CommissionOfflineJSON.data(["minutes": 60]), contentType: "application/json", bodyFilename: nil, localResponse: try CommissionOfflineJSON.data(["item": ["id": -2, "minutes": 60]]), localID: -2, createdAt: Date())
        let fixture = try fixture(dates: [], infos: [shared, newer, untouched], resources: [resource], operations: [booking])
        defer { fixture.close() }
        let image = Data([1, 2, 3, 4])
        _ = try await apiClient(fixture).uploadCommissionPhoto(commissionId: 10, imageData: image, caption: "Offline erfasst")
        let previous = fixture.store.snapshot.operations
        let photo = try #require(previous.first { $0.bodyFilename != nil })
        let account = SHA256.hash(data: Data("\(baseURL.absoluteString)|1".utf8)).map { String(format: "%02x", $0) }.joined()
        let root = fixture.directory.appendingPathComponent(account)
        let file = root.appendingPathComponent(try #require(photo.bodyFilename))
        let bytes = try Data(contentsOf: file)
        try fixture.store.applyReadConfirmations([ProcessInfoVisibleItem(id: "shared", version: 1), ProcessInfoVisibleItem(id: "newer", version: 1)])
        #expect(fixture.store.snapshot.operations.map(\.id) == previous.map(\.id))
        #expect(fixture.store.snapshot.operations.map(\.body) == previous.map(\.body))
        #expect(try Data(contentsOf: file) == bytes)
        let persisted = try JSONDecoder().decode(CommissionOfflineSnapshot.self, from: Data(contentsOf: root.appendingPathComponent("state.json")))
        #expect(persisted.operations.map(\.id) == previous.map(\.id))
        let own = try #require(persisted.resources["/api/commissions/10/infos"])
        let messages = try #require(CommissionOfflineJSON.object(own.data)["items"] as? [[String: Any]])
        #expect(messages.first { $0["id"] as? String == "shared" }?["is_unread"] as? Bool == false)
        #expect(messages.first { $0["id"] as? String == "newer" }?["is_unread"] as? Bool == true)
        #expect(messages.first { $0["id"] as? String == "untouched" }?["is_unread"] as? Bool == true)
        let other = try #require(persisted.resources[sharedPath])
        #expect(try (CommissionOfflineJSON.object(other.data)["items"] as? [[String: Any]])?.first?["is_unread"] as? Bool == false)
    }

    @Test func anOlderInfoRefreshCannotUndoConfirmedBulkReads() async throws {
        let message = processInfo("office", body: "Zusatzinfo", isUnread: true)
        let fixture = try fixture(dates: [], infos: [message])
        defer { fixture.close() }
        let path = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(200, try processInfoResponse([message]))], for: path)
        fixture.scenario.hold(path)
        let client = apiClient(fixture)
        let task = Task { try await client.fetchProcessInfos(commissionId: 10, refresh: true) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        try fixture.store.applyReadConfirmations([ProcessInfoVisibleItem(id: "office", version: 1)])
        fixture.scenario.release(path)
        do { _ = try await task.value } catch is CancellationError {}
        let resource = try #require(fixture.store.snapshot.resources["/api/commissions/10/infos"])
        let messages = try #require(CommissionOfflineJSON.object(resource.data)["items"] as? [[String: Any]])
        #expect(messages.first?["is_unread"] as? Bool == false)
    }

    @Test func anOlderHeldListResponseCannotRestoreAnOrderAfterIts404() async throws {
        let item = try listCommission(8)
        let list = try listResource([item])
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": item]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [list, detail])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let path = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: list.path, query: list.query, payload: ["items": [item]]))], for: path)
        fixture.scenario.hold(path)
        let task = Task { try await client.fetchCommissions(scope: .all, status: .all, refresh: true) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        fixture.scenario.stopHoldingNewResponses(path)
        fixture.scenario.setReplies([.response(200, try missingCommissionResponse(8))], for: path)
        try await expectMissingCommission(8, client: client)
        fixture.scenario.release(path)
        let delayed = try await task.value
        #expect(delayed.isEmpty)
        #expect(fixture.store.snapshot.unavailableCommissionIDs == [8])
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: nil)?.isEmpty == true)
    }

    @Test func aFreshServerListCanRestoreAnOrderThatIsAvailableAgain() async throws {
        let item = try listCommission(8)
        let list = try listResource([item])
        let fixture = try fixture(dates: [], resources: [list])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let path = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(200, try missingCommissionResponse(8))], for: path)
        try await expectMissingCommission(8, client: client)
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: list.path, query: list.query, payload: ["items": [item]]))], for: path)
        let restored = try await client.fetchCommissions(scope: .all, status: .all, refresh: true)
        #expect(restored.map(\.id) == [8])
        #expect(fixture.store.snapshot.unavailableCommissionIDs?.contains(8) == false)
    }

    @Test func aPendingCommissionUpdateCannotReinsertAnUnavailableOrderIntoAList() async throws {
        let item = try listCommission(8)
        let detail = CommissionOfflineResource(path: "/api/commissions/8", query: [], data: try CommissionOfflineJSON.data(["item": item]), fetchedAt: Date())
        let list = try listResource([item])
        let fixture = try fixture(dates: [], resources: [detail, list])
        defer { fixture.close() }
        _ = try await fixture.store.execute(path: detail.path + "/start", method: "POST", body: Data("{}".utf8), contentType: "application/json", accept: "application/json")
        fixture.scenario.setReplies([.response(200, try missingCommissionResponse(8))], for: "/api/mobile/offline-data")
        try await expectMissingCommission(8, client: apiClient(fixture))
        #expect(fixture.store.snapshot.operations.count == 1)
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: nil)?.isEmpty == true)
    }

    @Test(arguments: [true, false])
    func aLateListResponseDoesNotOverwriteANewerFilteredResult(sameQuery: Bool) async throws {
        var oldItem = try listCommission(20, ownerID: 2)
        oldItem["title"] = "Alter Stand"
        var newItem = oldItem
        newItem["title"] = "Aktueller Stand"
        let original = try listResource([oldItem], ownerID: sameQuery ? 2 : nil)
        let selected = try listResource([newItem], ownerID: 2)
        let fixture = try fixture(dates: [], resources: [original])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let path = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: original.path, query: original.query, payload: ["items": [oldItem]]))], for: path)
        fixture.scenario.hold(path)
        let task = Task { try await client.fetchCommissions(scope: .all, status: .all, userId: sameQuery ? 2 : nil, refresh: true) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        fixture.scenario.stopHoldingNewResponses(path)
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: selected.path, query: selected.query, payload: ["items": [newItem]]))], for: path)
        let fresh = try await client.fetchCommissions(scope: .all, status: .all, userId: 2, refresh: true)
        #expect(fresh.first?.title == "Aktueller Stand")
        fixture.scenario.release(path)
        _ = try await task.value
        #expect(try fixture.store.cachedCommissions(scope: .all, status: .all, userId: 2)?.first?.title == "Aktueller Stand")
    }

    @Test func legacySnapshotsWithoutUnavailableOrderMetadataRemainReadable() throws {
        let data = try CommissionOfflineJSON.data(["resources": [:], "operations": [], "media": [:], "preparation": [], "preparationErrors": [:], "lastOperations": [:], "idMappings": [:], "nextID": -1])
        let snapshot = try JSONDecoder().decode(CommissionOfflineSnapshot.self, from: data)
        #expect(snapshot.unavailableCommissionIDs == nil)
        #expect(snapshot.preparationRequests == nil)
        #expect(snapshot.operations.isEmpty)
    }

    @Test func cacheFreshnessStartsWhenTheResponseArrivesWhileOrderingUsesTheRequestStart() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let path = "/api/mobile/offline-data"
        let parent = "/api/commissions/10"
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: parent, payload: ["item": listCommission(10)]))], for: path)
        fixture.scenario.hold(path)
        let task = Task { try await client.fetchCommission(id: 10, refresh: true) }
        defer { task.cancel(); fixture.scenario.release(path) }
        try await waitUntil { fixture.scenario.hasHeldResponse(path) }
        let releasedAt = Date()
        fixture.scenario.release(path)
        _ = try await task.value
        let resource = try #require(fixture.store.snapshot.resources[parent])
        let requestedAt = try #require(resource.requestStartedAt)
        #expect(requestedAt <= releasedAt)
        #expect(resource.fetchedAt >= releasedAt)
    }

    @Test(arguments: ["object", "order"])
    func photoRefreshLoadsNewPhotosEvenWhenCacheIsFresh(context: String) async throws {
        let path = "/api/commissions/10/photos"
        let query = [CommissionOfflineQuery(name: "context", value: context)]
        let resource = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let cached = try await client.fetchCommissionPhotos(commissionId: 10, context: context)
        #expect(cached.isEmpty)
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, query: query, payload: ["items": [photo(50, context: context)]]))], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchCommissionPhotos(commissionId: 10, context: context, refresh: true)

        #expect(refreshed.map(\.id) == [50])
        #expect(refreshed.first?.context == context)
        let stored = try await client.fetchCommissionPhotos(commissionId: 10, context: context)
        #expect(stored.map(\.id) == [50])
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)

        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, query: query, payload: ["items": []]))], for: "/api/mobile/offline-data")
        let removed = try await client.fetchCommissionPhotos(commissionId: 10, context: context, refresh: true)
        #expect(removed.isEmpty)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 2)
    }

    @Test(arguments: ["object", "order"])
    func photoRefreshUsesFilteredOfflineFallbackFromSharedCache(context: String) async throws {
        let path = "/api/commissions/10/photos"
        let items = [photo(50, context: "object"), photo(51, context: "order")]
        let resource = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["items": items]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchCommissionPhotos(commissionId: 10, context: context, entity: "building", refresh: true)

        #expect(refreshed.map(\.id) == [context == "object" ? 50 : 51])
        #expect(refreshed.first?.context == context)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
    }

    @Test func photoRefreshPreservesPendingUploads() async throws {
        let path = "/api/commissions/10/photos"
        let query = [CommissionOfflineQuery(name: "context", value: "order")]
        let resource = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let pending = try await client.uploadCommissionPhoto(commissionId: 10, imageData: Data("image".utf8), caption: "Offline erfasst")
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, query: query, payload: ["items": [photo(50, context: "order")]]))], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchCommissionPhotos(commissionId: 10, context: "order", refresh: true)

        #expect(Set(refreshed.map(\.id)) == Set([50, pending.item.id]))
        #expect(fixture.store.snapshot.operations.count == 1)
    }

    @Test func commissionRefreshUpdatesFreshlyCachedDetails() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let path = "/api/commissions/10"
        let cached = try await client.fetchCommission(id: 10)
        let resource = try #require(fixture.store.snapshot.resources[path])
        var payload = try CommissionOfflineJSON.object(resource.data)
        var item = try #require(payload["item"] as? [String: Any])
        item["title"] = "Aktueller Auftrag"
        payload["item"] = item
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, payload: payload))], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchCommission(id: 10, refresh: true)

        #expect(cached.title != refreshed.title)
        #expect(refreshed.title == "Aktueller Auftrag")
    }

    @Test func contactSelectionReplacesEvenARecentCachedFormerTenantWithTheCurrentServerResult() async throws {
        let path = "/api/commissions/10/contacts"
        let formerContact: [String: Any] = ["person_id": 50, "name": "Ausgeschiedener Vertragspartner", "email": "former@example.invalid", "additional_numbers": [String]()]
        let resource = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["contact_items": [formerContact]]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let refreshPath = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, payload: ["contact_items": []]))], for: refreshPath)

        let contacts = try await client.fetchCommissionContacts(commissionId: 10)

        #expect(contacts.isEmpty)
        let cached = try await client.fetchCommissionContacts(commissionId: 10, refresh: false)
        #expect(cached.isEmpty)
        #expect(fixture.scenario.count(refreshPath) == 1)
    }

    private func sectionIDs(client: APIClient, section: String, refresh: Bool) async throws -> [Int] {
        switch section {
        case "materials": return try await client.fetchMaterials(commissionId: 10, refresh: refresh).map(\.id)
        case "time": return try await client.fetchTimeEntries(commissionId: 10, refresh: refresh).map(\.id)
        case "history": return try await client.fetchCommissionHistory(commissionId: 10, refresh: refresh).map(\.id)
        case "contacts": return try await client.fetchCommissionContacts(commissionId: 10, refresh: refresh).compactMap(\.personId)
        case "appointments": return try await client.fetchCommissionAppointments(commissionId: 10, refresh: refresh).map(\.id)
        default: return try await client.fetchCommissionAttachments(commissionId: 10, refresh: refresh).map(\.id)
        }
    }

    @Test(arguments: ["materials", "time", "history", "contacts", "appointments", "attachments"])
    func sectionRefreshLoadsNewEntriesFromFreshCache(section: String) async throws {
        let path = "/api/commissions/10/" + section
        let field = section == "contacts" ? "contact_items" : "items"
        let resource = CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data([field: []]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let cached = try await sectionIDs(client: client, section: section, refresh: false)
        #expect(cached.isEmpty)
        var item: [String: Any] = ["id": 50, "commission_id": 10]
        switch section {
        case "materials":
            item["item"] = ["id": 1, "item_number": "1", "name": "Material", "unit": "Stück", "qr_code_payload": "1", "stock_quantity": 10, "reorder_level": 0]
            item["movement_type"] = "withdrawal"
            item["quantity"] = 2
        case "time":
            item["user"] = try CommissionOfflineJSON.object(JSONEncoder().encode(user))
            item["minutes"] = 60
            item["deviation_minutes"] = 0
            item["deviation_percent"] = 0
            item["review_status"] = "ok"
        case "history":
            item["action"] = "commission.update"
            item["title"] = "Auftrag aktualisiert"
            item["actor_name"] = "One"
        case "contacts":
            item["person_id"] = 50
            item["name"] = "Bewohner"
            item["additional_numbers"] = [String]()
        case "appointments":
            item["recipient_email"] = "tenant@example.invalid"
            item["status"] = "pending"
            item["proposals"] = [[String: Any]]()
        default:
            item["source_entity_name"] = "Commission"
            item["original_filename"] = "dokument.pdf"
            item["mime_type"] = "application/pdf"
            item["size_bytes"] = 5
            item["is_image"] = false
            item["content_path"] = path + "/50/content"
        }
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, payload: [field: [item]]))], for: "/api/mobile/offline-data")

        let refreshed = try await sectionIDs(client: client, section: section, refresh: true)

        #expect(refreshed == [50])
        let stored = try await sectionIDs(client: client, section: section, refresh: false)
        #expect(stored == [50])
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
    }

    @Test func offlineCompletionsDisappearFromRelatedOrdersBeforeAndAfterAcknowledgement() async throws {
        let path = "/api/commissions/20/related"
        let query = [CommissionOfflineQuery(name: "page", value: "1"), CommissionOfflineQuery(name: "scope", value: "mine")]
        let item: [String: Any] = ["commission": ["id": 10, "local_status": "in_progress", "positions": [], "is_own": true], "relationship": "building", "direct_access": true]
        let payload: [String: Any] = ["items": [item], "total": 1, "page": 1, "pages": 1, "counts": ["building": 1]]
        let resource = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(payload), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let initial = try await client.fetchRelatedCommissions(commissionId: 20, refresh: false)
        #expect(initial.items.map(\.id) == [10])
        let completed = try await client.completeCommission(id: 10, completed: true, tenantCharge: false, reason: nil, confirmMissingMaterial: true)
        let operation = try #require(fixture.store.snapshot.operations.first)
        let pending = try await client.fetchRelatedCommissions(commissionId: 20, refresh: false)
        #expect(pending.items.isEmpty)
        #expect(pending.total == 0)
        var confirmed = try CommissionOfflineJSON.object(JSONEncoder().encode(completed))
        confirmed["is_own"] = true
        let receipt = try CommissionOfflineJSON.data(["id": operation.id, "payload": ["item": confirmed], "my_time": [:], "references": [:]])
        fixture.scenario.setReplies([.response(200, receipt)], for: "/api/mobile/offline-operations")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.operations.isEmpty }
        fixture.store.setActive(false)
        let acknowledged = try await client.fetchRelatedCommissions(commissionId: 20, refresh: false)
        #expect(acknowledged.items.isEmpty)
        #expect(acknowledged.total == 0)
        #expect(fixture.store.snapshot.operations.isEmpty)
    }

    @Test func relatedOrderScopesUseSeparateOfflineCaches() async throws {
        let path = "/api/commissions/10/related"
        let resources = try [CommissionScopeFilter.mine, .all].map { scope in
            let query = [CommissionOfflineQuery(name: "page", value: "1"), CommissionOfflineQuery(name: "scope", value: scope.rawValue)]
            let id = scope == .mine ? 20 : 21
            let item: [String: Any] = ["commission": ["id": id, "local_status": "in_progress", "positions": [], "is_own": scope == .mine], "relationship": "building", "direct_access": true]
            let payload: [String: Any] = ["items": [item], "total": 1, "page": 1, "pages": 1, "counts": ["building": 1]]
            return CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(payload), fetchedAt: Date())
        }
        let fixture = try fixture(dates: [], resources: resources)
        defer { fixture.close() }
        let client = apiClient(fixture)
        let own = try await client.fetchRelatedCommissions(commissionId: 10, refresh: false)
        let all = try await client.fetchRelatedCommissions(commissionId: 10, scope: .all, refresh: false)
        #expect(own.items.map(\.id) == [20])
        #expect(all.items.map(\.id) == [21])
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)
    }

    @Test func relatedOrderCacheNotificationsDoNotTriggerAnotherServerRefresh() async throws {
        let path = "/api/commissions/10/related"
        let query = [CommissionOfflineQuery(name: "page", value: "1"), CommissionOfflineQuery(name: "scope", value: "mine")]
        let payload: [String: Any] = ["items": [], "total": 0, "page": 1, "pages": 1, "counts": [:]]
        let resource = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(payload), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let initialRevision = fixture.store.revision

        for _ in 0..<30 {
            let cached = try await client.fetchRelatedCommissions(commissionId: 10, refresh: false)
            #expect(cached.items.isEmpty)
        }
        #expect(fixture.store.revision == initialRevision)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)

        let item: [String: Any] = ["commission": ["id": 20, "local_status": "in_progress", "positions": [], "is_own": true], "relationship": "building", "direct_access": true]
        let updated: [String: Any] = ["items": [item], "total": 1, "page": 1, "pages": 1, "counts": ["building": 1]]
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, query: query, payload: updated))], for: "/api/mobile/offline-data")
        let refreshed = try await client.fetchRelatedCommissions(commissionId: 10)
        #expect(refreshed.items.map(\.id) == [20])
        let refreshedRevision = fixture.store.revision

        for _ in 0..<30 {
            let cached = try await client.fetchRelatedCommissions(commissionId: 10, refresh: false)
            #expect(cached == refreshed)
        }
        #expect(fixture.store.revision == refreshedRevision)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
    }

    @Test func emptyCommissionCacheCanBeReadRepeatedlyWithoutNetworkOrRevisionChanges() throws {
        let path = "/api/commissions"
        let query = [CommissionOfflineQuery(name: "scope", value: "mine"), CommissionOfflineQuery(name: "status", value: "active")]
        let resource = CommissionOfflineResource(path: path, query: query, data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: .distantPast)
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let revision = fixture.store.revision

        for _ in 0..<30 {
            let cached = try fixture.store.cachedCommissions(scope: .mine, status: .active, userId: nil)
            #expect(cached != nil)
            #expect(cached?.isEmpty == true)
        }

        #expect(fixture.store.revision == revision)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)
    }

    @Test func cachedCommissionListIncludesQueuedOrdersWithTheirCreationDate() async throws {
        let resource = CommissionOfflineResource(path: "/api/commissions", query: [CommissionOfflineQuery(name: "scope", value: "mine")], data: try CommissionOfflineJSON.data(["items": []]), fetchedAt: Date())
        let fixture = try fixture(dates: [], resources: [resource])
        defer { fixture.close() }
        let data = try await fixture.store.execute(path: "/api/commissions/simple", method: "POST", body: CommissionOfflineJSON.data(["title": "Neuer Auftrag", "commission_text": "Beschreibung"]), contentType: "application/json", accept: "application/json")
        let created = try JSONDecoder().decode(ItemResponse<Commission>.self, from: data).item
        let cached = try fixture.store.cachedCommissions(scope: .mine, status: .all, userId: nil)
        #expect(cached?.map(\.id) == [created.id])
        #expect(cached?.first?.recordingDate != nil)
        #expect(fixture.store.snapshot.operations.count == 1)
    }

    @Test func processInfoRefreshFindsOwnBackendMessageInFreshEmptyCache() async throws {
        let fixture = try fixture(dates: [], infos: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let cached = try await client.fetchProcessInfos(commissionId: 10)
        #expect(cached.items.isEmpty)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 0)
        let message = processInfo("backend", body: "Im Backend ergänzt", isUnread: false)
        fixture.scenario.setReplies([.response(200, try processInfoResponse([message]))], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchProcessInfos(commissionId: 10, refresh: true)

        #expect(refreshed.items.map(\.id) == ["backend"])
        #expect(refreshed.items.first?.body == "Im Backend ergänzt")
        #expect(refreshed.items.first?.isUnread == false)
        let stored = try await client.fetchProcessInfos(commissionId: 10)
        #expect(stored.items.map(\.id) == ["backend"])
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)

        var edited = message
        edited["body"] = "Im Backend geändert"
        edited["version"] = 2
        fixture.scenario.setReplies([.response(200, try processInfoResponse([edited]))], for: "/api/mobile/offline-data")
        let updated = try await client.fetchProcessInfos(commissionId: 10, refresh: true)
        #expect(updated.items.first?.body == "Im Backend geändert")
        #expect(updated.items.first?.version == 2)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 2)
    }

    @Test func processInfoRefreshPreservesPendingMessagesAndReadReceipts() async throws {
        let message = processInfo("office", body: "Vorhandene Information", isUnread: true)
        let fixture = try fixture(dates: [], infos: [message])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let pending = try await client.createProcessInfo(commissionId: 10, requestId: UUID().uuidString, body: "Noch nicht übertragen")
        _ = try await client.markProcessInfosRead(commissionId: 10, items: [ProcessInfoVisibleItem(id: "office", version: 1)])
        let added = processInfo("backend", body: "Neue Information", isUnread: false)
        fixture.scenario.setReplies([.response(200, try processInfoResponse([message, added]))], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchProcessInfos(commissionId: 10, refresh: true)

        #expect(Set(refreshed.items.map(\.id)) == Set(["office", "backend", pending.id]))
        #expect(refreshed.items.first(where: { $0.id == "office" })?.isUnread == false)
        #expect(refreshed.items.first(where: { $0.id == pending.id })?.body == "Noch nicht übertragen")
        #expect(fixture.store.snapshot.operations.count == 2)
    }

    @Test func oldDeniedReadReceiptsRecoverWithoutDiscardingAnUnsentBooking() async throws {
        var read = CommissionOfflineOperation(path: "/api/commissions/10/infos/read", method: "POST", body: try CommissionOfflineJSON.data(["items": [["id": "office", "version": 1]]]), contentType: "application/json", bodyFilename: nil, localResponse: try CommissionOfflineJSON.data(["total": 0, "by_commission": [:]]), localID: -1, createdAt: Date())
        read.blocked = true
        read.error = "Zugriff verweigert"
        read.errorDetails = try CommissionOfflineJSON.data(["code": "rejected"])
        read.scopedDependencies = true
        var booking = CommissionOfflineOperation(path: "/api/commissions/10/time", method: "POST", body: try CommissionOfflineJSON.data(["minutes": 60]), contentType: "application/json", bodyFilename: nil, localResponse: try CommissionOfflineJSON.data(["item": ["id": -2, "minutes": 60]]), localID: -2, createdAt: Date())
        booking.blocked = true
        booking.error = "Zeitbuchung benötigt Prüfung"
        let fixture = try fixture(dates: [], operations: [read, booking])
        defer { fixture.close() }
        #expect(fixture.store.snapshot.operations.first?.blocked == false)
        fixture.scenario.setReplies([.response(403, try CommissionOfflineJSON.data(["code": "rejected", "message": "Der Auftrag gehört einem Kollegen."]))], for: "/api/mobile/offline-operations")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.operations.count == 1 }
        #expect(fixture.store.snapshot.operations.first?.id == booking.id)
        #expect(fixture.store.snapshot.operations.first?.body == booking.body)
        #expect(fixture.store.snapshot.operations.first?.error == booking.error)
        #expect(fixture.store.snapshot.operations.first?.blocked == true)
    }

    @Test func readingAnInfoSharedByTwoOrdersCountsTheMessageOnlyOnceAndKeepsOtherInfosUnread() throws {
        let shared = processInfo("shared", body: "Gleicher Vorgang", isUnread: true)
        let other = processInfo("other", body: "Anderer Vorgang", isUnread: true)
        let resources = try Dictionary(uniqueKeysWithValues: [(10, shared), (20, shared), (30, other)].map { id, message in
            let path = "/api/commissions/\(id)/infos"
            return (path, CommissionOfflineResource(path: path, query: [], data: try CommissionOfflineJSON.data(["items": [message]]), fetchedAt: Date()))
        })
        let requested: [[String: Any]] = [["id": "shared", "version": 1]]
        let summary = try CommissionOfflineJSON.readInfoSummary(requested: requested, messages: [shared], resources: resources, total: 2, counts: [10: 1, 20: 1, 30: 1])
        #expect(summary["total"] as? Int == 1)
        #expect(summary["by_commission"] as? [String: Int] == ["10": 0, "20": 0, "30": 1])
        let operation = CommissionOfflineOperation(path: "/api/commissions/10/infos/read", method: "POST", body: try CommissionOfflineJSON.data(["items": requested]), contentType: "application/json", bodyFilename: nil, localResponse: try CommissionOfflineJSON.data(summary), localID: -1, createdAt: Date())
        let updated = try CommissionOfflineJSON.overlay(resources, operations: [operation])
        for id in [10, 20] {
            let resource = try #require(updated["/api/commissions/\(id)/infos"])
            let messages = try #require(CommissionOfflineJSON.object(resource.data)["items"] as? [[String: Any]])
            #expect(messages.first?["is_unread"] as? Bool == false)
        }
        let untouched = try #require(updated["/api/commissions/30/infos"])
        #expect(try (CommissionOfflineJSON.object(untouched.data)["items"] as? [[String: Any]])?.first?["is_unread"] as? Bool == true)
    }

    @Test func processInfoRefreshFallsBackToCacheAndPendingMessagesOffline() async throws {
        let message = processInfo("office", body: "Offline verfügbar", isUnread: false)
        let fixture = try fixture(dates: [], infos: [message])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let pending = try await client.createProcessInfo(commissionId: 10, requestId: UUID().uuidString, body: "Offline erfasst")
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: "/api/mobile/offline-data")

        let refreshed = try await client.fetchProcessInfos(commissionId: 10, refresh: true)

        #expect(Set(refreshed.items.map(\.id)) == Set(["office", pending.id]))
        #expect(refreshed.items.first(where: { $0.id == "office" })?.body == "Offline verfügbar")
        #expect(refreshed.items.first(where: { $0.id == pending.id })?.body == "Offline erfasst")
        #expect(fixture.store.snapshot.operations.count == 1)
        #expect(fixture.scenario.count("/api/mobile/offline-data") == 1)
    }

    @Test func successfulMonthPreparationClearsOldErrorsAndDoesNotRepeatDays() async throws {
        let dates = (1...30).map { String(format: "2026-11-%02d", $0) }
        let fixture = try fixture(dates: dates, cached: true, oldErrors: true)
        defer { fixture.close() }
        let store = fixture.store
        #expect(store.preparationIssues.count == 1)
        #expect(store.preparationIssues.first?.paths.count == 30)
        store.setActive(true)
        try await waitUntil { store.snapshot.preparation.isEmpty }
        #expect(store.snapshot.preparationErrors.isEmpty)
        #expect(store.preparationIssues.isEmpty)
        #expect(store.message.isEmpty)
        #expect(dates.allSatisfy { fixture.scenario.count("/api/my-time?date=" + $0) == 1 })
        try store.retrySynchronization()
        try await Task.sleep(for: .milliseconds(100))
        #expect(dates.allSatisfy { fixture.scenario.count("/api/my-time?date=" + $0) == 1 })
        store.stop()
        let reopened = CommissionOfflineStore(storageDirectory: fixture.directory)
        reopened.setActive(false)
        try reopened.bind(user: user, baseURL: baseURL, token: "reopened")
        #expect(reopened.snapshot.preparation.isEmpty)
        #expect(reopened.snapshot.preparationErrors.isEmpty)
        reopened.stop()
    }

    @Test func failedDayDoesNotFailOtherDaysAndItsErrorClearsAfterRetry() async throws {
        let first = "2026-11-01"
        let second = "2026-11-02"
        let fixture = try fixture(dates: [first, second])
        defer { fixture.close() }
        let key = "/api/my-time?date=" + first
        fixture.scenario.setReplies([.response(503, Data("{\"message\":\"Zeitdaten vorübergehend nicht erreichbar.\"}".utf8)), .response(200, PreparationScenario.dayData(first))], for: key)
        let store = fixture.store
        store.setActive(true)
        try await waitUntil { store.snapshot.resources["/api/my-time?date=" + second] != nil }
        #expect(store.snapshot.preparation == [key])
        #expect(store.snapshot.preparationErrors == [key: "Zeitdaten vorübergehend nicht erreichbar."])
        #expect(store.message.isEmpty)
        try store.retrySynchronization()
        try await waitUntil { store.snapshot.preparation.isEmpty }
        #expect(store.snapshot.preparationErrors.isEmpty)
        #expect(fixture.scenario.count(key) == 2)
        #expect(fixture.scenario.count("/api/my-time?date=" + second) == 1)
    }

    @Test func aBadResourceAndFailedConfigurationKeepSuccessfulReadsAndPersistPreciseDiagnostics() async throws {
        let invalid = "/api/obsolete-resource"
        let valid = "/api/time-tasks"
        let config = "/api/mobile/config"
        let batch = "/api/mobile/offline-data"
        let fixture = try fixture(dates: [], preparation: [invalid, valid, config])
        defer { fixture.close() }
        let response = try CommissionOfflineJSON.data(["items": [
            ["path": invalid, "query": [], "status": 400, "payload": ["code": "invalid_resource", "message": "Dieser Datenbereich ist nicht freigegeben."]],
            ["path": valid, "query": [], "status": 200, "payload": ["items": []]],
        ]])
        fixture.scenario.setReplies([.response(200, response)], for: batch)
        fixture.scenario.setReplies([
            .response(503, try CommissionOfflineJSON.data(["message": "Einstellungen vorübergehend nicht verfügbar."])),
            .response(200, try CommissionOfflineJSON.data(["password_login_enabled": true])),
        ], for: config)
        let store = fixture.store
        store.setActive(true)
        try await waitUntil { store.snapshot.preparationErrors.count == 2 }
        #expect(store.snapshot.resources[valid] != nil)
        #expect(store.snapshot.preparationErrors[valid] == nil)
        #expect(Set(store.snapshot.preparation) == Set([invalid, config]))
        #expect(store.snapshot.preparationRequests?[invalid]?.httpStatus == 400)
        #expect(store.snapshot.preparationRequests?[config]?.httpStatus == 503)
        #expect(store.snapshot.preparationRequests?[config]?.path == config)
        let requests = store.preparationIssues.flatMap(\.requests)
        #expect(requests.contains { $0.path == invalid && $0.method == "GET" && $0.httpStatus == 400 })
        #expect(requests.contains { $0.path == config && $0.method == "GET" && $0.httpStatus == 503 })
        store.stop()
        let reopened = fixture.makeStore()
        reopened.setActive(false)
        defer { reopened.stop() }
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        #expect(reopened.snapshot.preparationRequests?[invalid]?.httpStatus == 400)
        #expect(reopened.snapshot.preparationRequests?[config]?.httpStatus == 503)
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: invalid, payload: ["items": []]))], for: batch)
        reopened.setActive(true)
        try await waitUntil { reopened.snapshot.preparation.isEmpty }
        #expect(reopened.snapshot.preparationErrors.isEmpty)
        #expect(reopened.snapshot.preparationRequests?.isEmpty != false)
        #expect(reopened.snapshot.resources[valid] != nil)
    }

    @Test func aServerSideLoadErrorKeepsItsSuccessfulHTTPStatusAndReturnedData() async throws {
        let path = "/api/time-tasks"
        let fixture = try fixture(dates: [], preparation: [path])
        defer { fixture.close() }
        let payload: [String: Any] = ["items": [], "sync_error": "Weitere Daten konnten nicht nachgeladen werden."]
        fixture.scenario.setReplies([.response(200, try resourceResponse(path: path, payload: payload))], for: "/api/mobile/offline-data")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparationErrors[path] != nil }
        #expect(fixture.store.snapshot.resources[path] != nil)
        #expect(fixture.store.snapshot.preparationRequests?[path]?.httpStatus == 200)
        #expect(fixture.store.preparationIssues.first?.requests.first?.path == path)
    }

    @Test func aRejectedBatchIsReportedAsTheBatchRequestInsteadOfInventingIndividualStatuses() async throws {
        let paths = ["/api/time-tasks", "/api/appointment-windows"]
        let fixture = try fixture(dates: [], preparation: paths)
        defer { fixture.close() }
        let batch = "/api/mobile/offline-data"
        fixture.scenario.setReplies([.response(400, try CommissionOfflineJSON.data(["message": "Dieser Datenbereich ist nicht freigegeben."]))], for: batch)
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.preparationErrors.count == 2 }
        for issue in fixture.store.preparationIssues {
            #expect(issue.requests.contains { $0.path == batch && $0.method == "POST" && $0.httpStatus == 400 })
            #expect(issue.requests.contains { paths.contains($0.path) && $0.method == "GET" && $0.httpStatus == nil })
        }
    }

    @Test func failedWritesKeepTheirStatusAndOriginalPayloadAcrossRestarts() async throws {
        var operation = CommissionOfflineOperation(
            path: "/api/commissions/10/reject", method: "POST", body: try CommissionOfflineJSON.data(["reason": "Rückfrage"]),
            contentType: "application/json", bodyFilename: nil, localResponse: Data("{}".utf8), localID: -1, createdAt: Date()
        )
        operation.scopedDependencies = true
        let fixture = try fixture(dates: [], operations: [operation])
        defer { fixture.close() }
        fixture.scenario.setReplies([.response(409, try CommissionOfflineJSON.data(["code": "commission_closed", "message": "Der Auftrag wurde storniert."]))], for: "/api/mobile/offline-operations")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.operations.first?.blocked == true }
        #expect(fixture.store.snapshot.operations.first?.httpStatus == 409)
        #expect(fixture.store.snapshot.operations.first?.body == operation.body)
        fixture.store.stop()
        let reopened = CommissionOfflineStore(storageDirectory: fixture.directory)
        reopened.setActive(false)
        defer { reopened.stop() }
        try reopened.bind(user: user, baseURL: baseURL, token: fixture.token)
        let restored = try #require(reopened.snapshot.operations.first)
        #expect(restored.httpStatus == 409)
        #expect(restored.body == operation.body)
        #expect(SynchronizationItem(operation: restored).requests.first?.httpStatus == 409)
    }

    @Test func offlinePreparationShowsOneConnectionMessageAndRecovers() async throws {
        let first = "2026-11-01"
        let second = "2026-11-02"
        let fixture = try fixture(dates: [first, second])
        defer { fixture.close() }
        fixture.scenario.setReplies([.failure(.notConnectedToInternet), .response(200, PreparationScenario.dayData(first))], for: "/api/my-time?date=" + first)
        let store = fixture.store
        store.setActive(true)
        try await waitUntil { !store.preparationMessage.isEmpty }
        #expect(store.snapshot.preparation.count == 2)
        #expect(store.snapshot.preparationErrors.isEmpty)
        #expect(store.message.isEmpty)
        try store.retrySynchronization()
        try await waitUntil { store.snapshot.preparation.isEmpty }
        #expect(store.preparationMessage.isEmpty)
        #expect(store.snapshot.preparationErrors.isEmpty)
    }

    @Test func cancelledBackgroundReadDoesNotBecomeSynchronizationError() async throws {
        let date = "2026-11-01"
        let fixture = try fixture(dates: [date], cached: true, queued: false)
        defer { fixture.close() }
        let key = "/api/my-time?date=" + date
        fixture.scenario.setReplies([.failure(.cancelled)], for: key)
        let store = fixture.store
        store.setActive(true)
        _ = try await store.execute(path: "/api/my-time", method: "GET", queryItems: [URLQueryItem(name: "date", value: date)], body: nil, contentType: nil, accept: "application/json")
        try await waitUntil { fixture.scenario.count(key) == 1 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.message.isEmpty)
        #expect(store.preparationMessage.isEmpty)
        #expect(store.snapshot.preparationErrors.isEmpty)
        #expect(store.snapshot.preparation.isEmpty)
    }

    @Test func cancellingAHeldReadPreventsItsLateResponseFromBeingDelivered() async throws {
        let requestedDate = Date(timeIntervalSince1970: 1_780_000_000)
        let date = Formatters.apiDateText(requestedDate)
        let key = "/api/my-time?date=" + date
        let fixture = try fixture(dates: [date], cached: true, queued: false)
        defer { fixture.close() }
        fixture.scenario.hold(key)
        let client = apiClient(fixture)
        let task = Task { try await client.fetchMyTime(date: requestedDate, refresh: true) }
        defer { task.cancel(); fixture.scenario.release(key) }
        try await waitUntil { fixture.scenario.hasHeldResponse(key) }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Die abgebrochene Abfrage darf keine Antwort mehr liefern.")
        } catch {
            #expect(error.isRequestCancellation)
        }
        fixture.scenario.release(key)
        #expect(fixture.store.preparationMessage.isEmpty)
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
    }

    @Test func cancelledDeliveryIssueReadDoesNotSetAMessage() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        fixture.scenario.setReplies([.failure(.cancelled)], for: "/api/mobile/delivery-issues")
        await fixture.store.loadDeliveryIssues()
        #expect(fixture.store.message.isEmpty)
        #expect(fixture.store.snapshot.preparationErrors.isEmpty)
    }

    private func scopedCommission(_ fields: [String: Any] = [:]) throws -> Commission {
        var payload: [String: Any] = ["id": 10, "local_status": "in_progress", "positions": []]
        payload.merge(fields) { _, value in value }
        return try JSONDecoder().decode(Commission.self, from: JSONSerialization.data(withJSONObject: payload))
    }

    @Test func tenantChargeDefaultIsPreservedOfflineAndOptionalForOlderOrders() throws {
        let commission = try scopedCommission(["tenant_charge_default": true])
        let restored = try JSONDecoder().decode(Commission.self, from: JSONEncoder().encode(commission))
        let older = try scopedCommission()
        #expect(restored.tenantChargeDefault == true)
        #expect(older.tenantChargeDefault == nil)
    }

    @Test func aDifferentTenantIsEncodedWithTheOrder() throws {
        let request = SimpleCommissionCreateRequest(
            clientRequestId: UUID().uuidString, objectType: "license_agreement", objectId: 4,
            commissionTypeId: 100, craftActivityId: 20, craftsmanUserId: 1,
            title: "Reparatur", commissionText: "Reparatur", contactPerson: nil,
            executionDate: nil, notifyTenants: true, tenantChargeRecipient: "401:501"
        )
        let payload = try CommissionOfflineJSON.object(JSONEncoder().encode(request))
        #expect(payload["tenant_charge_recipient"] as? String == "401:501")
        #expect(payload["notify_tenants"] as? Bool == true)
    }

    @Test func economicUnitOrdersShowTheWholeScopeAboveTheirReferenceAddress() throws {
        let commission = try scopedCommission([
            "object_type": "economic_unit", "economic_unit_idnum": "123", "economic_unit_name": "Parkstraße",
            "apartment_address": "Parkstraße 1",
        ])
        #expect(commission.isEconomicUnitOrder)
        #expect(commission.objectDisplayTitle == "Gesamte Wirtschaftseinheit")
        #expect(commission.economicUnitDisplayName == "123 · Parkstraße")
        #expect(commission.addressLabel == "Orientierungsadresse")
        #expect(commission.apartmentAddress == "Parkstraße 1")
    }

    @Test func economicUnitScopeSurvivesTheCodableOfflineRoundTrip() throws {
        let commission = try scopedCommission([
            "object_type": "economic_unit", "economic_unit_idnum": "123", "economic_unit_name": "Parkstraße",
            "apartment_address": "Parkstraße 1",
        ])
        let restored = try JSONDecoder().decode(Commission.self, from: JSONEncoder().encode(commission))
        #expect(restored.isEconomicUnitOrder)
        #expect(restored.economicUnitDisplayName == commission.economicUnitDisplayName)
        #expect(restored.apartmentAddress == commission.apartmentAddress)
    }

    @Test func buildingOrdersWithEconomicUnitMetadataKeepTheirAddressHeading() throws {
        let commission = try scopedCommission([
            "object_type": "building", "economic_unit_idnum": "123", "economic_unit_name": "Parkstraße",
            "apartment_address": "Parkstraße 1",
        ])
        #expect(!commission.isEconomicUnitOrder)
        #expect(commission.objectDisplayTitle == "Parkstraße 1")
        #expect(commission.addressLabel == "Adresse")
    }

    @Test func responsesWithoutScopeMetadataRemainReadable() throws {
        let commission = try scopedCommission(["apartment_address": "Parkstraße 1"])
        #expect(!commission.isEconomicUnitOrder)
        #expect(commission.objectDisplayTitle == "Parkstraße 1")
        #expect(commission.economicUnitDisplayName == nil)
        #expect(commission.addressLabel == "Adresse")
    }

    @Test func economicUnitOrdersRemainIdentifiableWithoutANameOrNumber() throws {
        let commission = try scopedCommission(["object_type": "economic_unit", "apartment_address": "Parkstraße 1"])
        #expect(commission.isEconomicUnitOrder)
        #expect(commission.objectDisplayTitle == "Gesamte Wirtschaftseinheit")
        #expect(commission.economicUnitDisplayName == nil)
    }

    @Test func refreshingACachedDayReturnsNewInspectionTime() async throws {
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let dateText = Formatters.apiDateText(date)
        let path = "/api/my-time"
        let cached = CommissionOfflineResource(
            path: path,
            query: [CommissionOfflineQuery(name: "date", value: dateText)],
            data: PreparationScenario.dayData(dateText),
            fetchedAt: Date()
        )
        let fixture = try fixture(dates: [], resources: [cached])
        defer { fixture.close() }
        let client = apiClient(fixture)

        let entry: [String: Any] = [
            "id": 7, "minutes": 35, "service_date": dateText, "is_free_time": false,
            "safety_inspection": ["id": 24, "title": "Spielplatzkontrolle"]
        ]
        let payload = try CommissionOfflineJSON.data([
            "date": dateText, "recorded_minutes": 35, "status": "complete", "items": [entry]
        ])
        let key = path + "?date=" + dateText
        fixture.scenario.setReplies([.response(200, payload)], for: key)

        let previous = try await client.fetchMyTime(date: date)
        #expect(previous.items.isEmpty)
        #expect(fixture.scenario.count(key) == 0)

        let refreshed = try await client.fetchMyTime(date: date, refresh: true)
        #expect(refreshed.recordedMinutes == 35)
        #expect(refreshed.items.first?.safetyInspection?.id == 24)
        #expect(fixture.scenario.count(key) == 1)
    }

    @Test func objectSearchReusesMemoryAndRemembersOnlyCommittedSearches() async throws {
        let path = "/api/commission-objects/search"
        let key = path + "?q=Erika&context=all&hierarchy=1&limit=30"
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let response = try CommissionOfflineJSON.data([
            "items": [CommissionObjectSearchTests.apartment, CommissionObjectSearchTests.tenant],
        ])
        fixture.scenario.setReplies([.response(200, response)], for: key)

        let items = try await client.searchCommissionObjects(query: "Erika")
        #expect(CommissionObjectSearchRow.grouped(items).last?.selection?.tenantName == "Erika Muster")
        _ = try await client.searchCommissionObjects(query: "Erika")
        #expect(fixture.scenario.count(key) == 1)
        #expect(!fixture.store.snapshot.resources.values.contains { $0.path == path })

        fixture.store.rememberCommissionObjectSearch("  Erika ")
        #expect(fixture.store.snapshot.resources.values.contains { $0.path == path })

        let offlineKey = path + "?q=NE-3&context=all&hierarchy=1&limit=1"
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: offlineKey)
        let offline = try await client.searchCommissionObjects(query: "NE-3", limit: 1)
        #expect(offline.first?.licenseAgreement?.idNum == "MV-4")
    }

    @Test func standaloneApartmentsCannotBeQueuedForCreation() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let body = SimpleCommissionCreateRequest(
            clientRequestId: UUID().uuidString, objectType: "use_unit", objectId: 3,
            commissionTypeId: 100, craftActivityId: 20, craftsmanUserId: 1,
            title: "Reparatur", commissionText: "Reparatur", contactPerson: nil,
            executionDate: nil, notifyTenants: false
        )

        do {
            _ = try await client.createSimpleCommission(body: body, photos: [])
            Issue.record("Eine Wohnung wurde als Auftragsziel akzeptiert.")
        } catch APIError.invalidCommissionObject {
            #expect(fixture.store.snapshot.operations.isEmpty)
        }
    }

    @Test func mobileParentSelectionsAreQueuedWithTheirRealObjectLevelAndId() async throws {
        let fixture = try fixture(dates: [])
        defer { fixture.close() }
        let client = apiClient(fixture)
        let contract = try JSONDecoder().decode(
            CommissionObjectChoice.self, from: CommissionOfflineJSON.data(CommissionObjectSearchTests.tenant)
        )

        for level in [CommissionObjectLevel.building, .economicUnit] {
            let choice = try #require(contract.parentChoice(at: level))
            let order = try await client.createSimpleCommission(
                body: SimpleCommissionCreateRequest(
                    clientRequestId: UUID().uuidString, objectType: choice.objectType, objectId: choice.objectId,
                    commissionTypeId: 100, craftActivityId: 20, craftsmanUserId: 1,
                    title: "Reparatur", commissionText: "Reparatur", contactPerson: nil,
                    executionDate: nil, notifyTenants: false
                ),
                photos: []
            )
            let operation = try #require(fixture.store.snapshot.operations.last)
            let payload = try CommissionOfflineJSON.object(operation.body)
            #expect(order.objectType == level.rawValue)
            #expect(payload["object_type"] as? String == level.rawValue)
            #expect(payload["object_id"] as? Int == choice.objectId)
        }
    }

    private func timeReceipt(_ operation: CommissionOfflineOperation, date: String) throws -> [String: Any] {
        let userData = try CommissionOfflineJSON.object(JSONEncoder().encode(user))
        let item: [String: Any] = ["id": 200, "commission_id": 10, "user": userData, "minutes": 60, "service_date": date, "deviation_minutes": 0, "deviation_percent": 0, "review_status": "ok"]
        let day: [String: Any] = ["date": date, "recorded_minutes": 60, "status": "complete", "items": [["id": 200, "minutes": 60, "service_date": date, "is_free_time": false]]]
        return ["id": operation.id, "payload": ["item": item], "my_time": [date: day], "references": [:]]
    }

    private func confirmTime(_ fixture: PreparationFixture, date: String) async throws {
        _ = try await fixture.store.execute(path: "/api/commissions/10/time", method: "POST", body: CommissionOfflineJSON.data(["minutes": 60, "service_date": date]), contentType: "application/json", accept: "application/json")
        let operation = try #require(fixture.store.snapshot.operations.first)
        let receipt = try CommissionOfflineJSON.data(timeReceipt(operation, date: date))
        fixture.scenario.setReplies([.response(200, receipt)], for: "/api/mobile/offline-operations")
        fixture.store.setActive(true)
        try await waitUntil { fixture.store.snapshot.operations.isEmpty }
        fixture.store.setActive(false)
    }

    @Test func aConfirmedBookingClearsTheConnectionWarningAfterPreparationFailed() async throws {
        let date = "2026-11-01"
        let key = "/api/my-time?date=" + date
        let fixture = try fixture(dates: [date], cached: true)
        defer { fixture.close() }
        let refreshPath = "/api/mobile/offline-data"
        fixture.scenario.hold(refreshPath)
        defer { fixture.scenario.release(refreshPath) }
        fixture.scenario.setReplies([.failure(.notConnectedToInternet)], for: key)
        fixture.store.setActive(true)
        try await waitUntil { !fixture.store.preparationMessage.isEmpty }
        fixture.store.setActive(false)
        try await confirmTime(fixture, date: date)
        #expect(fixture.store.preparationMessage.isEmpty)
        #expect(fixture.store.snapshot.preparation.isEmpty)
        #expect(fixture.store.snapshot.operations.isEmpty)
    }

    @Test(arguments: ["day", "documents"])
    func anOlderConnectionFailureAfterConfirmationDoesNotRestoreAConnectionWarning(source: String) async throws {
        let date = "2026-11-01"
        let nextDate = "2026-11-02"
        let dayKey = "/api/my-time?date=" + date
        let nextKey = "/api/my-time?date=" + nextDate
        let documentPath = "/api/commissions/10/photos"
        let queued = source == "day" ? [dayKey, nextKey] : [documentPath, nextKey]
        let fixture = try fixture(dates: [date, nextDate], cached: true, queued: false, preparation: queued)
        defer { fixture.close() }
        let store = fixture.store
        let heldPath = source == "day" ? dayKey : "/api/mobile/offline-data"
        var replies: [PreparationReply] = [.failure(.timedOut)]
        if source == "documents" {
            replies.append(.response(200, try resourceResponse(path: documentPath, payload: ["items": []])))
        }
        fixture.scenario.setReplies(replies, for: heldPath)
        fixture.scenario.hold(heldPath)
        defer { fixture.scenario.release(heldPath) }
        let startedAt = Date()
        store.setActive(true)
        try await waitUntil { fixture.scenario.hasHeldResponse(heldPath) }
        store.setActive(false)
        try await confirmTime(fixture, date: date)
        var warnings: [String] = []
        let observation = store.$preparationMessage.sink { if !$0.isEmpty { warnings.append($0) } }
        defer { observation.cancel() }
        store.setActive(true)
        fixture.scenario.release(heldPath)
        try await waitUntil { (store.snapshot.resources[nextKey]?.fetchedAt ?? .distantPast) >= startedAt }
        if source == "day" { #expect(fixture.scenario.count(heldPath) == 1) }
        else { #expect(fixture.scenario.count(heldPath) >= 2) }
        #expect(store.snapshot.preparation.isEmpty)
        #expect(store.snapshot.preparationErrors.isEmpty)
        #expect(store.preparationMessage.isEmpty)
        #expect(warnings.isEmpty)
        let data = try #require(store.snapshot.resources[dayKey]?.data)
        #expect(try JSONDecoder().decode(MyTimeDay.self, from: data).recordedMinutes == 60)
    }

    @Test func olderDayResponseAfterBookingDoesNotOverwriteConfirmationOrReportCancellation() async throws {
        let date = "2026-11-01"
        let key = "/api/my-time?date=" + date
        let fixture = try fixture(dates: [date], cached: true, queued: false)
        defer { fixture.close() }
        fixture.scenario.hold(key)
        let store = fixture.store
        store.setActive(true)
        _ = try await store.execute(path: "/api/my-time", method: "GET", queryItems: [URLQueryItem(name: "date", value: date)], body: nil, contentType: nil, accept: "application/json")
        try await waitUntil { fixture.scenario.hasHeldResponse(key) }
        store.setActive(false)
        _ = try await store.execute(path: "/api/commissions/10/time", method: "POST", body: CommissionOfflineJSON.data(["minutes": 60, "service_date": date]), contentType: "application/json", accept: "application/json")
        let operation = try #require(store.snapshot.operations.first)
        let receipt = try CommissionOfflineJSON.data(timeReceipt(operation, date: date))
        fixture.scenario.setReplies([.response(200, receipt)], for: "/api/mobile/offline-operations")
        store.setActive(true)
        try await waitUntil { store.snapshot.operations.isEmpty }
        fixture.scenario.release(key)
        try await Task.sleep(for: .milliseconds(100))
        let data = try await store.execute(path: "/api/my-time", method: "GET", queryItems: [URLQueryItem(name: "date", value: date)], body: nil, contentType: nil, accept: "application/json")
        #expect(try JSONDecoder().decode(MyTimeDay.self, from: data).recordedMinutes == 60)
        #expect(store.message.isEmpty)
        #expect(store.preparationMessage.isEmpty)
        #expect(store.snapshot.preparationErrors.isEmpty)
    }
}

@MainActor
private final class PreparationFixture {
    let directory: URL
    let store: CommissionOfflineStore
    let scenario: PreparationScenario
    let token: String
    let session: URLSession
    private var stores: [CommissionOfflineStore]
    private var cleanupTask: Task<Void, Never>?

    init(directory: URL, store: CommissionOfflineStore, scenario: PreparationScenario, token: String, session: URLSession) {
        self.directory = directory
        self.store = store
        self.scenario = scenario
        self.token = token
        self.session = session
        stores = [store]
    }

    func makeStore() -> CommissionOfflineStore {
        let reopened = CommissionOfflineStore(storageDirectory: directory, session: session)
        stores.append(reopened)
        return reopened
    }

    @discardableResult
    func close() -> Task<Void, Never> {
        if let cleanupTask { return cleanupTask }
        let pendingTasks = stores.map { $0.stop() }
        let cleanup = Task {
            for task in pendingTasks { await task.value }
            session.invalidateAndCancel()
            PreparationRegistry.shared.remove(token)
            try? FileManager.default.removeItem(at: directory)
        }
        cleanupTask = cleanup
        return cleanup
    }
}

private enum PreparationReply {
    case response(Int, Data)
    case failure(URLError.Code)
}

private final class PreparationScenario: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [String: [PreparationReply]] = [:]
    private var requests: [String: Int] = [:]
    private var heldKeys: Set<String> = []
    private var heldResponses: [String: [(PreparationURLProtocol, PreparationReply)]] = [:]

    static func key(for url: URL) -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        return url.path + (components?.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    func hold(_ key: String) {
        lock.lock()
        defer { lock.unlock() }
        heldKeys.insert(key)
    }

    func stopHoldingNewResponses(_ key: String) {
        lock.lock()
        defer { lock.unlock() }
        heldKeys.remove(key)
    }

    func hasHeldResponse(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !(heldResponses[key] ?? []).isEmpty
    }

    func deferIfHeld(_ reply: PreparationReply, for url: URL, connection: PreparationURLProtocol) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let key = Self.key(for: url)
        guard heldKeys.contains(key) else { return false }
        heldResponses[key, default: []].append((connection, reply))
        return true
    }

    func release(_ key: String) {
        lock.lock()
        let responses = heldResponses.removeValue(forKey: key) ?? []
        heldKeys.remove(key)
        lock.unlock()
        for (connection, reply) in responses { connection.deliver(reply) }
    }

    static func dayData(_ date: String) -> Data {
        try! JSONSerialization.data(withJSONObject: ["date": date, "recorded_minutes": 0, "status": "missing", "items": []])
    }

    func setReplies(_ values: [PreparationReply], for key: String) {
        lock.lock()
        defer { lock.unlock() }
        replies[key] = values
    }

    func count(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return requests[key, default: 0]
    }

    func reply(to url: URL) -> PreparationReply {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let key = Self.key(for: url)
        lock.lock()
        defer { lock.unlock() }
        requests[key, default: 0] += 1
        if var values = replies[key], let value = values.first {
            if values.count > 1 { values.removeFirst(); replies[key] = values }
            return value
        }
        if url.path == "/api/my-time", let date = components?.queryItems?.first(where: { $0.name == "date" })?.value {
            return .response(200, Self.dayData(date))
        }
        return .response(200, Data("{\"items\":[]}".utf8))
    }
}

private final class PreparationRegistry: @unchecked Sendable {
    static let shared = PreparationRegistry()
    private let lock = NSLock()
    private var scenarios: [String: PreparationScenario] = [:]

    func register(_ scenario: PreparationScenario) -> String {
        lock.lock()
        defer { lock.unlock() }
        let token = UUID().uuidString
        scenarios[token] = scenario
        return token
    }

    func scenario(for token: String) -> PreparationScenario? {
        lock.lock()
        defer { lock.unlock() }
        return scenarios[token]
    }

    func remove(_ token: String) {
        lock.lock()
        defer { lock.unlock() }
        scenarios[token] = nil
    }
}

private final class PreparationURLProtocol: URLProtocol, @unchecked Sendable {
    private let deliveryLock = NSRecursiveLock()
    private var stopped = false
    private var delivered = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let authorization = request.value(forHTTPHeaderField: "Authorization"),
              let scenario = PreparationRegistry.shared.scenario(for: String(authorization.dropFirst("Bearer ".count))) else {
            deliver(.failure(.userAuthenticationRequired))
            return
        }
        let reply = scenario.reply(to: url)
        if !scenario.deferIfHeld(reply, for: url, connection: self) { deliver(reply) }
    }

    func deliver(_ reply: PreparationReply) {
        deliveryLock.lock()
        defer { deliveryLock.unlock() }
        guard !stopped, !delivered, let url = request.url else { return }
        delivered = true
        switch reply {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .response(let status, let data):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            guard !stopped else { return }
            client?.urlProtocol(self, didLoad: data)
            guard !stopped else { return }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        deliveryLock.lock()
        stopped = true
        deliveryLock.unlock()
    }
}
