import CryptoKit
import Foundation

struct SynchronizationWindow {
    static let days = 20
    private let dates: ClosedRange<Date>

    init(now: Date) {
        dates = now.addingTimeInterval(-TimeInterval(Self.days * 24 * 60 * 60))...now
    }

    func contains(_ date: Date?) -> Bool {
        guard let date else { return false }
        return dates.contains(date)
    }

    func isOlderError(_ error: String?, createdAt: Date) -> Bool {
        error != nil && createdAt < dates.lowerBound
    }
}

struct SynchronizationDeliveryIssue {
    let createdAt: Date
    let message: String

    init?(_ item: [String: Any]) {
        guard let timestamp = item["created_at"] as? String,
              let date = Formatters.synchronizationDate(timestamp),
              let message = item["message"] as? String else { return nil }
        createdAt = date
        self.message = message
    }
}

struct SynchronizationRequest: Codable, Hashable {
    let method: String
    let path: String
    let httpStatus: Int?

    enum CodingKeys: String, CodingKey {
        case method, path
        case httpStatus = "http_status"
    }

    init?(method: String, path: String, httpStatus: Int? = nil) {
        let safePath = String(path.prefix(while: { $0 != "?" && $0 != "#" }))
        guard ["GET", "POST", "PATCH", "DELETE"].contains(method),
              safePath.hasPrefix("/api/"), safePath.count <= 512,
              !safePath.contains("\\"), safePath.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              httpStatus.map({ (100...599).contains($0) }) ?? true else { return nil }
        self.method = method
        self.path = safePath
        self.httpStatus = httpStatus
    }
}

extension SynchronizationItem {
    init(operation: CommissionOfflineOperation) {
        self.init(
            id: operation.id,
            entityID: operation.groupID,
            title: operation.title,
            createdAt: operation.createdAt,
            error: operation.error,
            details: operation.errorDetails.flatMap { String(data: $0, encoding: .utf8) },
            errorCode: operation.errorCode,
            requests: SynchronizationRequest(
                method: operation.method, path: operation.path,
                httpStatus: operation.error == nil ? nil : operation.httpStatus
            ).map { [$0] } ?? []
        )
    }
}

struct SynchronizationReportEntry: Encodable {
    let module: String
    let title: String
    let entityID: Int?
    let createdAt: String?
    let error: String?
    let errorCode: String?
    let requests: [SynchronizationRequest]
    let totalRequests: Int

    enum CodingKeys: String, CodingKey {
        case module, title, error, requests
        case entityID = "entity_id"
        case createdAt = "created_at"
        case errorCode = "error_code"
        case totalRequests = "total_requests"
    }

    init?(item: SynchronizationItem, module: String, now: Date) {
        guard SynchronizationWindow(now: now).contains(item.createdAt),
              item.error != nil || now.timeIntervalSince(item.createdAt) >= 5 * 60 else { return nil }
        self.module = module
        title = item.title
        entityID = item.entityID > 0 ? item.entityID : nil
        createdAt = item.createdAt.ISO8601Format()
        error = item.error.map { Self.errorSummary($0, details: item.details) }
        errorCode = error == nil ? nil : item.errorCode.map { String($0.prefix(64)) }
        let uniqueRequests = Self.sortedRequests(item.requests)
        totalRequests = uniqueRequests.count
        requests = Array(uniqueRequests.prefix(20))
    }

    init(issue: SynchronizationPreparationIssue) {
        module = "commissions"
        title = issue.title
        entityID = issue.entityID
        createdAt = issue.createdAt?.ISO8601Format()
        error = Self.errorSummary(issue.messages.joined(separator: " · "))
        errorCode = nil
        let uniqueRequests = Self.sortedRequests(issue.requests)
        totalRequests = uniqueRequests.count
        requests = Array(uniqueRequests.prefix(20))
    }

    private static func sortedRequests(_ requests: [SynchronizationRequest]) -> [SynchronizationRequest] {
        Set(requests).sorted {
            if ($0.httpStatus != nil) != ($1.httpStatus != nil) { return $0.httpStatus != nil }
            return ($0.path, $0.method, $0.httpStatus ?? 0) < ($1.path, $1.method, $1.httpStatus ?? 0)
        }
    }

    private static func errorSummary(_ message: String, details: String? = nil) -> String {
        var summary = message
        if let details, !details.isEmpty, summary.hasSuffix(details) {
            summary.removeLast(details.count)
            summary = summary.trimmingCharacters(in: CharacterSet(charactersIn: ": ").union(.whitespacesAndNewlines))
        }
        if summary.hasPrefix("Serverfehler "), let separator = summary.firstIndex(of: ":") {
            let body = String(summary[summary.index(after: separator)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let first = body.first, "{[<".contains(first) {
                let payload = try? CommissionOfflineJSON.object(Data(body.utf8))
                summary = payload?["message"] as? String ?? String(summary[..<separator])
            }
        }
        let firstLine = summary.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let text = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Die Synchronisierung benötigt Prüfung." : String(text.prefix(500))
    }
}

struct SynchronizationReport: Encodable {
    let deviceID: String
    let appVersion: String
    let appBuild: String
    let entries: [SynchronizationReportEntry]
    let totalEntries: Int

    enum CodingKeys: String, CodingKey {
        case entries
        case deviceID = "device_id"
        case appVersion = "app_version"
        case appBuild = "app_build"
        case totalEntries = "total_entries"
    }

    init(deviceID: String, appVersion: String, appBuild: String, entries: [SynchronizationReportEntry]) {
        self.deviceID = deviceID
        self.appVersion = appVersion
        self.appBuild = appBuild
        totalEntries = entries.count
        self.entries = Array(entries.sorted { first, second in
            if (first.error != nil) != (second.error != nil) { return first.error != nil }
            return (first.createdAt ?? "") < (second.createdAt ?? "")
        }.prefix(100))
    }
}

@MainActor
final class SynchronizationReporter {
    private let defaults: UserDefaults
    private var pendingReports = Set<String>()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func sendIfNeeded(
        _ report: SynchronizationReport,
        baseURL: URL,
        userID: Int,
        now: Date = Date(),
        send: (SynchronizationReport) async throws -> Void
    ) async {
        let account = Data("\(baseURL.absoluteString)|\(userID)|\(report.deviceID)".utf8)
        let key = "synchronizationReport." + SHA256.hash(data: account).map { String(format: "%02x", $0) }.joined()
        let attemptKey = key + ".lastAttempt"
        let unresolvedKey = key + ".unresolved"
        let signatureKey = key + ".signature"
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let encoded = try? encoder.encode(report) else { return }
        let signature = SHA256.hash(data: encoded).map { String(format: "%02x", $0) }.joined()

        guard !Task.isCancelled, !pendingReports.contains(key),
              !report.entries.isEmpty || defaults.bool(forKey: unresolvedKey) else { return }
        if !report.entries.isEmpty, defaults.string(forKey: signatureKey) == signature,
           let lastAttempt = defaults.object(forKey: attemptKey) as? Date,
           (0..<(30 * 60)).contains(now.timeIntervalSince(lastAttempt)) { return }

        pendingReports.insert(key)
        defer { pendingReports.remove(key) }
        defaults.set(now, forKey: attemptKey)
        defaults.set(signature, forKey: signatureKey)
        if !report.entries.isEmpty { defaults.set(true, forKey: unresolvedKey) }

        do {
            try await send(report)
            if report.entries.isEmpty { defaults.removeObject(forKey: unresolvedKey) }
        } catch {
            return
        }
    }
}
