import CryptoKit
import Foundation
import Testing
@testable import WattNu

@MainActor
struct FreeTimeChangesTests {
    private func entry(_ overrides: [String: Any] = [:]) throws -> MyTimeEntry {
        let fields: [String: Any] = [
            "id": 42, "minutes": 30, "service_date": "2099-01-01",
            "is_free_time": true, "can_edit": true, "created_at": "2026-10-24T22:30:00Z"
        ]
        let data = try JSONSerialization.data(withJSONObject: fields.merging(overrides) { _, value in value })
        return try JSONDecoder().decode(MyTimeEntry.self, from: data)
    }

    private func client() -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FreeTimeChangesURLProtocol.self]
        let client = APIClient(baseURL: URL(string: "https://free-time.example.invalid")!, session: URLSession(configuration: configuration))
        client.accessToken = "test-user"
        return client
    }

    @Test func olderBackendsKeepTheNewActionsDisabled() throws {
        let config = try JSONDecoder().decode(MobileConfig.self, from: Data("{\"password_login_enabled\":true}".utf8))
        #expect(config.allowFreeTimeChanges == nil)
        #expect(config.freeTimeChangeDays == nil)
        let item = try entry()
        #expect(!item.allowsFreeTimeChanges(enabled: config.allowFreeTimeChanges ?? false))
        let configured = try JSONDecoder().decode(MobileConfig.self, from: Data("{\"password_login_enabled\":true,\"allow_free_time_changes\":true,\"free_time_change_days\":7}".utf8))
        #expect(configured.allowFreeTimeChanges == true)
        #expect(configured.freeTimeChangeDays == 7)
    }

    @Test func changesRequireAFreeEntryAndCurrentServerPermission() throws {
        let variants: [[String: Any]] = [
            ["can_edit": false], ["can_edit": NSNull()], ["is_free_time": false],
            ["commission": ["id": 7, "number": "7", "title": "Auftrag"]],
            ["safety_inspection": ["id": 9, "title": "Prüfung"]]
        ]
        for fields in variants {
            let item = try entry(fields)
            #expect(!item.allowsFreeTimeChanges(enabled: true))
        }
        let item = try entry()
        #expect(!item.allowsFreeTimeChanges(enabled: false))
        #expect(item.allowsFreeTimeChanges(enabled: true))
    }

    @Test func deadlineIncludesTheLastGermanCalendarDayAndIgnoresServiceDate() throws {
        for (created, last, next) in [
            ("2026-10-24T22:30:00Z", "2026-11-01T22:59:59Z", "2026-11-01T23:00:00Z"),
            ("2026-03-28T23:30:00Z", "2026-04-05T21:59:59Z", "2026-04-05T22:00:00Z")
        ] {
            let item = try entry(["created_at": created, "service_date": "2099-01-01"])
            let lastMoment = try #require(Formatters.commissionCreationDate(last))
            let expired = try #require(Formatters.commissionCreationDate(next))
            #expect(item.allowsFreeTimeChanges(enabled: true, maxDays: 7, at: lastMoment))
            #expect(!item.allowsFreeTimeChanges(enabled: true, maxDays: 7, at: expired))
        }
    }

    @Test func limitedChangesRequireCreationDateWhileUnlimitedChangesDoNot() throws {
        let dates: [Any] = [NSNull(), "ungültig"]
        for created in dates {
            let item = try entry(["created_at": created])
            #expect(!item.allowsFreeTimeChanges(enabled: true, maxDays: 7))
            #expect(item.allowsFreeTimeChanges(enabled: true))
        }
    }

    @Test func updateSendsTheEntryFieldsAndDecodesTheUnchangedCreationDate() async throws {
        let item = try await client().updateFreeTimeEntry(
            entryId: 42, previousServiceDate: "2026-11-10", taskTemplateId: 17,
            serviceDate: try #require(Formatters.dateFromApiDate("2026-11-11")), minutes: 90, note: "  Korrigiert  "
        )
        #expect(item.id == 42)
        #expect(item.minutes == 90)
        #expect(item.serviceDate == "2026-11-11")
        #expect(item.createdAt == "2026-11-10T08:00:00Z")
    }

    @Test func deletionUsesItsOwnEndpointAndDoesNotNeedACommission() async throws {
        try await client().deleteFreeTimeEntry(entryId: 42, serviceDate: "2026-11-10")
    }

    @Test func mutationsRequireAuthenticationAndKeepServerRejectionsVisible() async throws {
        let client = client()
        let date = try #require(Formatters.dateFromApiDate("2026-11-11"))
        client.accessToken = nil
        do {
            try await client.deleteFreeTimeEntry(entryId: 42, serviceDate: "2026-11-10")
            Issue.record("Die Löschung muss eine Anmeldung verlangen.")
        } catch APIError.missingToken {}
        do {
            _ = try await client.updateFreeTimeEntry(entryId: 42, previousServiceDate: "2026-11-10", taskTemplateId: 17, serviceDate: date, minutes: 90, note: "Korrigiert")
            Issue.record("Die Bearbeitung muss eine Anmeldung verlangen.")
        } catch APIError.missingToken {}
        client.accessToken = "test-user"
        do {
            try await client.deleteFreeTimeEntry(entryId: 43, serviceDate: "2026-11-10")
            Issue.record("Eine abgelaufene Änderungsfrist muss gemeldet werden.")
        } catch APIError.serverStatus(let status, let message) {
            #expect(status == 403)
            #expect(message.contains("Änderungsfrist"))
        }
    }

    @Test func successfulEditsInvalidateBothAffectedDaysButKeepOtherCachedDays() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let baseURL = URL(string: "https://free-time.example.invalid")!
        let key = SHA256.hash(data: Data("\(baseURL.absoluteString)|1".utf8)).map { String(format: "%02x", $0) }.joined()
        let root = directory.appendingPathComponent(key)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var snapshot = CommissionOfflineSnapshot()
        for date in ["2026-11-10", "2026-11-11", "2026-11-12"] {
            let resource = CommissionOfflineResource(
                path: "/api/my-time", query: [CommissionOfflineQuery(name: "date", value: date)],
                data: try JSONSerialization.data(withJSONObject: ["date": date, "recorded_minutes": 30, "status": "complete", "items": []]), fetchedAt: Date()
            )
            snapshot.resources[resource.key] = resource
        }
        try JSONEncoder().encode(snapshot).write(to: root.appendingPathComponent("state.json"))
        let store = CommissionOfflineStore(storageDirectory: directory)
        store.setActive(false)
        defer { store.stop() }
        let user = AppUser(id: 1, email: "one@example.invalid", displayName: "Test", craftsmanErpId: nil, isAdmin: false, isForeman: false)
        try store.bind(user: user, baseURL: baseURL, token: "test-user")
        let client = client()
        client.commissionStore = store
        _ = try await client.updateFreeTimeEntry(
            entryId: 42, previousServiceDate: "2026-11-10", taskTemplateId: 17,
            serviceDate: try #require(Formatters.dateFromApiDate("2026-11-11")), minutes: 90, note: "Korrigiert"
        )
        for date in ["2026-11-10", "2026-11-11"] {
            let key = CommissionOfflineResource.key("/api/my-time", [CommissionOfflineQuery(name: "date", value: date)])
            #expect(store.snapshot.resources[key] == nil)
        }
        let otherKey = CommissionOfflineResource.key("/api/my-time", [CommissionOfflineQuery(name: "date", value: "2026-11-12")])
        #expect(store.snapshot.resources[otherKey] != nil)
        let persisted = try JSONDecoder().decode(CommissionOfflineSnapshot.self, from: Data(contentsOf: root.appendingPathComponent("state.json")))
        #expect(persisted.resources.count == 1)
    }
}

private final class FreeTimeChangesURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "free-time.example.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, request.value(forHTTPHeaderField: "Authorization") == "Bearer test-user" else {
            client?.urlProtocol(self, didFailWithError: URLError(.userAuthenticationRequired))
            return
        }
        do {
            var status = 200
            var payload: [String: Any] = [:]
            if url.path == "/api/my-time/free/43" {
                status = 403
                payload = ["message": "Die Änderungsfrist ist abgelaufen."]
            } else if url.path == "/api/my-time/free/42", request.httpMethod == "DELETE" {
                payload = [:]
            } else if url.path == "/api/my-time/free/42", request.httpMethod == "PATCH" {
                var data = request.httpBody ?? Data()
                if data.isEmpty, let stream = request.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    var buffer = [UInt8](repeating: 0, count: 1024)
                    while stream.hasBytesAvailable {
                        let count = stream.read(&buffer, maxLength: buffer.count)
                        if count <= 0 { break }
                        data.append(contentsOf: buffer.prefix(count))
                    }
                }
                let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                guard body?["task_template_id"] as? Int == 17, body?["minutes"] as? Int == 90,
                      body?["service_date"] as? String == "2026-11-11", body?["note"] as? String == "Korrigiert",
                      body?["user_id"] == nil, body?["created_at"] == nil else { throw URLError(.badServerResponse) }
                payload = ["item": ["id": 42, "minutes": 90, "service_date": "2026-11-11", "is_free_time": true,
                                    "can_edit": true, "created_at": "2026-11-10T08:00:00Z"]]
            } else {
                throw URLError(.badURL)
            }
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else { throw URLError(.badServerResponse) }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: payload))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
