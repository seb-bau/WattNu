import Foundation
import Testing
@testable import WattNu

@MainActor
struct SynchronizationReportTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let baseURL = URL(string: "https://example.invalid")!

    @Test func requestDetailsDistinguishReadReceiptsAndExcludeQueriesAndBodies() throws {
        var operation = CommissionOfflineOperation(
            path: "/api/commissions/10/infos/read", method: "POST",
            body: Data("{\"private\":\"message body\"}".utf8), contentType: "application/json", bodyFilename: nil,
            localResponse: Data("{}".utf8), localID: -1, createdAt: now
        )
        operation.error = "Die Lesebestätigung wurde abgelehnt."
        operation.httpStatus = 403
        #expect(operation.title == "Lesebestätigung")
        let item = SynchronizationItem(operation: operation)
        let entry = try #require(SynchronizationReportEntry(item: item, module: "commissions", now: now))
        #expect(entry.requests.first?.method == "POST")
        #expect(entry.requests.first?.path == operation.path)
        #expect(entry.requests.first?.httpStatus == 403)
        let data = try JSONEncoder().encode(entry)
        let payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let request = try #require((payload["requests"] as? [[String: Any]])?.first)
        #expect(request["http_status"] as? Int == 403)
        #expect(!String(decoding: data, as: UTF8.self).contains("message body"))
        operation.path = "/api/commissions/10/infos"
        #expect(operation.title == "Vorgangsinformation")
        operation.httpStatus = nil
        #expect(SynchronizationItem(operation: operation).requests.first?.httpStatus == nil)
        let sanitized = try #require(SynchronizationRequest(method: "GET", path: "/api/time-tasks/search?private=value#fragment", httpStatus: 404))
        #expect(sanitized.path == "/api/time-tasks/search")
    }

    @Test func groupedRequestDetailsAreBoundedAndKeepTheBatchFailureBeforeUnknownStatuses() throws {
        var requests = (1...25).compactMap { SynchronizationRequest(method: "GET", path: "/api/commissions/\($0)/time") }
        let batch = try #require(SynchronizationRequest(method: "POST", path: "/api/mobile/offline-data", httpStatus: 400))
        requests.append(contentsOf: [batch, batch])
        let issue = SynchronizationPreparationIssue(id: "group", title: "Daten konnten nicht aktualisiert werden", messages: ["Abruf abgelehnt"], paths: [], entityID: nil, createdAt: now, requests: requests)
        let entry = SynchronizationReportEntry(issue: issue)
        #expect(entry.totalRequests == 26)
        #expect(entry.requests.count == 20)
        #expect(entry.requests.first == batch)
        #expect(entry.requests.dropFirst().allSatisfy { $0.httpStatus == nil })
        let encoded = try JSONEncoder().encode(entry)
        let payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(payload["total_requests"] as? Int == 26)
        #expect((payload["requests"] as? [Any])?.count == 20)
    }

    @Test func malformedRequestDetailsAreOmittedWithoutInventingAStatusForOldQueues() throws {
        for path in ["https://example.invalid/api/commissions", "/admin/users", "/api/commissions\n", "/api/commissions\\10", "/api/" + String(repeating: "a", count: 513)] {
            #expect(SynchronizationRequest(method: "GET", path: path, httpStatus: 404) == nil)
        }
        #expect(SynchronizationRequest(method: "TRACE", path: "/api/commissions") == nil)
        #expect(SynchronizationRequest(method: "GET", path: "/api/commissions", httpStatus: 600) == nil)
        let item = SynchronizationItem(id: "old", entityID: 10, title: "Zeitbuchung", createdAt: now, error: "Bitte prüfen", details: nil)
        let entry = try #require(SynchronizationReportEntry(item: item, module: "commissions", now: now))
        #expect(entry.requests.isEmpty)
        #expect(entry.totalRequests == 0)
    }

    @Test func onlyTheLastTwentyDaysCountBeforeTheReportIsCapped() throws {
        let start = now.addingTimeInterval(-20 * 24 * 60 * 60)
        let window = SynchronizationWindow(now: now)
        let old = start.addingTimeInterval(-1)
        #expect(window.isOlderError("Konflikt", createdAt: old))
        #expect(!window.isOlderError(nil, createdAt: old))
        #expect(!window.isOlderError("Konflikt", createdAt: start))
        for module in ["commissions", "inspections"] {
            let dates = Array(repeating: old, count: 101) + [start, now, now.addingTimeInterval(1)]
            let entries = dates.compactMap { date in
                let item = SynchronizationItem(id: "test", entityID: 1, title: "Test", createdAt: date, error: "Konflikt", details: nil)
                return SynchronizationReportEntry(item: item, module: module, now: now)
            }
            let report = SynchronizationReport(deviceID: "device", appVersion: "1", appBuild: "1", entries: entries)
            #expect(report.totalEntries == 2)
            #expect(report.entries.compactMap(\.createdAt) == [start.ISO8601Format(), now.ISO8601Format()])
            let waiting = SynchronizationItem(id: "waiting", entityID: 1, title: "Test", createdAt: old, error: nil, details: nil)
            #expect(SynchronizationReportEntry(item: waiting, module: module, now: now) == nil)
        }
    }

    @Test func deliveryIssuesUseUtcForTimestampsWithoutAnOffsetAndExpireInMemory() throws {
        let issue = try #require(SynchronizationDeliveryIssue(["message": "Fehler", "created_at": "2026-03-26T14:00:00.000000"]))
        let sameDate = try #require(SynchronizationDeliveryIssue(["message": "Fehler", "created_at": "2026-03-26T15:00:00+01:00"]))
        #expect(issue.createdAt == sameDate.createdAt)
        let lastMoment = issue.createdAt.addingTimeInterval(20 * 24 * 60 * 60)
        #expect(SynchronizationWindow(now: lastMoment).contains(issue.createdAt))
        #expect(!SynchronizationWindow(now: lastMoment.addingTimeInterval(1)).contains(issue.createdAt))
        #expect(SynchronizationDeliveryIssue(["message": "Ohne Datum"]) == nil)
    }

    @Test func aFreshCompletionIsOmittedAndAnOlderWaitingEntryHasNoError() throws {
        let fresh = SynchronizationItem(
            id: "fresh", entityID: 10, title: "Auftrag abschließen", createdAt: now,
            error: nil, details: nil
        )
        #expect(SynchronizationReportEntry(item: fresh, module: "commissions", now: now) == nil)

        let waiting = try #require(SynchronizationReportEntry(item: fresh, module: "commissions", now: now.addingTimeInterval(301)))
        #expect(waiting.error == nil)
        #expect(waiting.entityID == 10)

        let failed = SynchronizationItem(
            id: "failed", entityID: 12, title: "Zeitbuchung", createdAt: now,
            error: "Serverfehler 409: {\"local\":\"private payload\"}",
            details: "{\"local\":\"private payload\"}", errorCode: "conflict"
        )
        let entry = try #require(SynchronizationReportEntry(item: failed, module: "commissions", now: now))
        #expect(entry.error == "Serverfehler 409")
        #expect(entry.errorCode == "conflict")
    }

    @Test func transmissionIsThrottledAcrossRestartsAndClearsTheLastReportOnce() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pending = SynchronizationItem(
            id: "pending", entityID: 10, title: "Zeitbuchung", createdAt: now,
            error: "Die Übertragung wurde abgelehnt.", details: nil
        )
        let entry = try #require(SynchronizationReportEntry(item: pending, module: "commissions", now: now))
        let report = SynchronizationReport(deviceID: "device", appVersion: "1.2.3", appBuild: "56", entries: [entry])
        let clear = SynchronizationReport(deviceID: "device", appVersion: "1.2.3", appBuild: "56", entries: [])
        var sentCounts = [Int]()
        let send: (SynchronizationReport) async throws -> Void = { sentCounts.append($0.totalEntries) }

        let reporter = SynchronizationReporter(defaults: defaults)
        await reporter.sendIfNeeded(clear, baseURL: baseURL, userID: 1, now: now, send: send)
        await reporter.sendIfNeeded(report, baseURL: baseURL, userID: 1, now: now, send: send)
        let restarted = SynchronizationReporter(defaults: defaults)
        await restarted.sendIfNeeded(report, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(300), send: send)
        await restarted.sendIfNeeded(clear, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(1800), send: send)
        await restarted.sendIfNeeded(clear, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(3600), send: send)
        #expect(sentCounts == [1, 0])
    }

    @Test func aResolvedProblemIsClearedBeforeTheReportingCooldownExpires() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let item = SynchronizationItem(id: "pending", entityID: 10, title: "Zeitbuchung", createdAt: now, error: "Vorübergehender Fehler", details: nil)
        let entry = try #require(SynchronizationReportEntry(item: item, module: "commissions", now: now))
        let report = SynchronizationReport(deviceID: "device", appVersion: "1.8.2", appBuild: "81", entries: [entry])
        let clear = SynchronizationReport(deviceID: "device", appVersion: "1.8.2", appBuild: "81", entries: [])
        var sent = [Int]()
        let reporter = SynchronizationReporter(defaults: defaults)
        await reporter.sendIfNeeded(report, baseURL: baseURL, userID: 1, now: now) { sent.append($0.totalEntries) }
        await reporter.sendIfNeeded(clear, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(60)) { sent.append($0.totalEntries) }
        await reporter.sendIfNeeded(clear, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(120)) { sent.append($0.totalEntries) }
        #expect(sent == [1, 0])
    }

    @Test func fewerRemainingProblemsReplaceTheOldReportWithoutWaitingThirtyMinutes() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let items = [10, 11].map { SynchronizationItem(id: String($0), entityID: $0, title: "Zeitbuchung", createdAt: now, error: "Bitte prüfen", details: nil) }
        let entries = items.compactMap { SynchronizationReportEntry(item: $0, module: "commissions", now: now) }
        let full = SynchronizationReport(deviceID: "device", appVersion: "1.8.2", appBuild: "81", entries: entries)
        let reduced = SynchronizationReport(deviceID: "device", appVersion: "1.8.2", appBuild: "81", entries: Array(entries.prefix(1)))
        var sent = [Int]()
        let reporter = SynchronizationReporter(defaults: defaults)
        await reporter.sendIfNeeded(full, baseURL: baseURL, userID: 1, now: now) { sent.append($0.totalEntries) }
        await reporter.sendIfNeeded(reduced, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(60)) { sent.append($0.totalEntries) }
        await reporter.sendIfNeeded(reduced, baseURL: baseURL, userID: 1, now: now.addingTimeInterval(120)) { sent.append($0.totalEntries) }
        #expect(sent == [2, 1])
    }
}
