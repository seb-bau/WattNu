import Foundation

struct CommissionOfflineQuery: Codable, Equatable {
    let name: String
    let value: String
}

struct CommissionOfflineResource: Codable {
    let path: String
    let query: [CommissionOfflineQuery]
    var data: Data
    var fetchedAt: Date
    var requestStartedAt: Date? = nil

    var requestDate: Date {
        requestStartedAt ?? fetchedAt
    }

    var key: String {
        Self.key(path, query)
    }

    static func key(_ path: String, _ query: [CommissionOfflineQuery] = []) -> String {
        guard !query.isEmpty else { return path }
        var components = URLComponents()
        components.path = path
        components.queryItems = query.sorted { ($0.name, $0.value) < ($1.name, $1.value) }.map {
            URLQueryItem(name: $0.name, value: $0.value)
        }
        return path + (components.percentEncodedQuery.map { "?" + $0 } ?? "")
    }
}

struct CommissionOfflineOperation: Codable, Identifiable {
    var id = UUID().uuidString.lowercased()
    var path: String
    let method: String
    var body: Data
    let contentType: String
    let bodyFilename: String?
    var base: Data?
    var predecessorID: String?
    var localResponse: Data
    let localID: Int
    let createdAt: Date
    var error: String?
    var errorDetails: Data?
    var httpStatus: Int? = nil
    var attempts = 0
    var retryAfter: Date?
    var blocked = false
    var photoIDs: [Int] = []
    var scopedDependencies: Bool?
    var knownBookingIDs: [Int]?
    var confirmDuplicate: Bool?

    var commissionID: Int? {
        let parts = path.split(separator: "/")
        return parts.count > 2 ? Int(parts[2]) : nil
    }

    var groupID: Int { commissionID ?? localID }

    var changesStatus: Bool {
        ["/start", "/reject", "/complete"].contains { path.hasSuffix($0) }
    }

    var createsBooking: Bool {
        method == "POST" && ["/time", "/materials"].contains { path.hasSuffix($0) }
    }

    var sequenceKey: String {
        let parts = path.split(separator: "/")
        guard parts.count >= 4 else { return path + "/\(localID)" }
        let parent = "/api/commissions/\(groupID)"
        if changesStatus || path.hasSuffix("/priority") { return parent + "/status" }
        let section = String(parts[3])
        if ["time", "photos", "materials"].contains(section) {
            let target = parts.count > 4 ? Int(parts[4]) ?? localID : localID
            return parent + "/" + section + "/\(target)"
        }
        return parent + "/" + section
    }

    var needsServerID: Bool {
        path.split(separator: "/").dropFirst(2).contains { (Int($0) ?? 0) < 0 }
    }

    var errorCode: String? {
        errorDetails.flatMap { try? CommissionOfflineJSON.object($0)["code"] as? String }
    }

    var canRetryClosedRejection: Bool {
        method == "POST" && path.hasSuffix("/reject") && errorCode == "commission_closed"
    }

    var title: String {
        if path == "/api/commissions/simple" { return "Auftrag anlegen" }
        if path.contains("/time") { return "Zeitbuchung" }
        if path.contains("/materials") { return "Materialbuchung" }
        if path.contains("/photos") { return "Foto" }
        if path.contains("/appointments") { return "Termin" }
        if path.hasSuffix("/infos/read") { return "Lesebestätigung" }
        if path.contains("/infos") { return "Vorgangsinformation" }
        if path.hasSuffix("/priority") { return "Hohe Priorität entfernen" }
        if path.hasSuffix("/start") { return "Auftrag starten" }
        if path.hasSuffix("/reject") { return "Auftrag ablehnen" }
        return "Auftrag abschließen"
    }
}

struct CommissionOfflineSnapshot: Codable {
    var resources: [String: CommissionOfflineResource] = [:]
    var operations: [CommissionOfflineOperation] = []
    var media: [String: String] = [:]
    var preparation: [String] = []
    var preparationErrors: [String: String] = [:]
    var preparationErrorDates: [String: Date]?
    var preparationRequests: [String: SynchronizationRequest]?
    var suspendedPreparationKeys: Set<String>?
    var lastOperations: [String: String] = [:]
    var idMappings: [String: Int] = [:]
    var unavailableCommissionIDs: Set<Int>?
    var nextID = -1
    var lastSynchronizedAt: Date?
    var deviceID: String?
    var queueVersion: Int?
}

struct SynchronizationPreparationIssue: Identifiable {
    let id: String
    let title: String
    let messages: [String]
    let paths: [String]
    let entityID: Int?
    let createdAt: Date?
    var requests: [SynchronizationRequest] = []
}

enum CommissionOfflineJSON {
    static func object(_ data: Data) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    static func data(_ value: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
    }

    static func normalized(path: String, payload: [String: Any], targetID: Int? = nil) -> Any {
        if path.split(separator: "/").count == 3 {
            let item = payload["item"] as? [String: Any] ?? payload
            return Dictionary(uniqueKeysWithValues: ["local_status", "assigned_user", "can_edit", "is_actionable", "accepted_appointment_from", "accepted_appointment_to", "accepted_appointment_comment", "accepted_appointment_is_manual", "accepted_appointment_has_time"].map {
                ($0, item[$0] ?? NSNull())
            })
        }
        if let targetID {
            guard let item = (payload["items"] as? [[String: Any]])?.first(where: { ($0["id"] as? Int) == targetID }) else { return NSNull() }
            let keys = ["id", "user", "task_template", "service_date", "minutes", "note", "deviation_reason", "work_minutes", "waiting_minutes", "material_minutes", "travel_minutes", "documentation_minutes", "extra_minutes", "review_status", "review_level", "quantity", "usage_status", "is_cancelled", "can_cancel", "caption", "source", "updated_at"]
            return item.filter { keys.contains($0.key) }
        }
        return payload
    }

    static func multipart(_ data: Data, contentType: String) -> [(String, Data)] {
        guard let boundary = contentType.components(separatedBy: "boundary=").last,
              let delimiter = ("--" + boundary.trimmingCharacters(in: CharacterSet(charactersIn: "\""))).data(using: .utf8),
              let separator = "\r\n\r\n".data(using: .utf8) else { return [] }
        var parts: [(String, Data)] = []
        var position = data.startIndex
        while let start = data.range(of: delimiter, in: position..<data.endIndex),
              let next = data.range(of: delimiter, in: start.upperBound..<data.endIndex) {
            let range = start.upperBound..<next.lowerBound
            if let split = data.range(of: separator, in: range),
               let headers = String(data: data[range.lowerBound..<split.lowerBound], encoding: .utf8),
               let nameStart = headers.range(of: "name=\""),
               let nameEnd = headers[nameStart.upperBound...].firstIndex(of: "\"") {
                let name = String(headers[nameStart.upperBound..<nameEnd])
                let end = max(split.upperBound, next.lowerBound - 2)
                parts.append((name, Data(data[split.upperBound..<end])))
            }
            position = next.lowerBound
        }
        return parts
    }

    static func readInfoSummary(requested: [[String: Any]], messages: [[String: Any]], resources: [String: CommissionOfflineResource], total: Int, counts: [Int: Int]) throws -> [String: Any] {
        let read = messages.filter { message in
            message["is_unread"] as? Bool == true && requested.contains {
                $0["id"] as? String == message["id"] as? String && $0["version"] as? Int == message["version"] as? Int
            }
        }
        var readByCommission: [Int: Int] = [:]
        for resource in resources.values where resource.path.hasSuffix("/infos") {
            let parts = resource.path.split(separator: "/")
            guard parts.count == 4, let id = Int(parts[2]) else { continue }
            let items = try object(resource.data)["items"] as? [[String: Any]] ?? []
            let count = items.filter { item in
                item["is_unread"] as? Bool == true && read.contains {
                    $0["id"] as? String == item["id"] as? String && $0["version"] as? Int == item["version"] as? Int
                }
            }.count
            readByCommission[id] = max(readByCommission[id] ?? 0, count)
        }
        var remaining = counts
        for (id, count) in readByCommission { remaining[id] = max(0, (remaining[id] ?? count) - count) }
        return [
            "total": max(0, total - read.count),
            "by_commission": Dictionary(uniqueKeysWithValues: remaining.map { (String($0.key), $0.value) }),
        ]
    }

    static func overlay(_ resources: [String: CommissionOfflineResource], operations: [CommissionOfflineOperation]) throws -> [String: CommissionOfflineResource] {
        guard !operations.isEmpty else { return resources }
        var result = resources
        var keysByPath = Dictionary(grouping: resources, by: { $0.value.path }).mapValues { $0.map { $0.key } }
        var changedPayloads: [String: [String: Any]] = [:]
        for operation in operations {
            let response = try object(operation.localResponse)
            let item = response["item"] as? [String: Any]
            let parts = operation.path.split(separator: "/").map(String.init)
            let parent = operation.commissionID.map { "/api/commissions/\($0)" }
            let isCommission = operation.path == "/api/commissions/simple" || ["start", "reject", "complete", "accepted", "priority"].contains(parts.last ?? "")
            let paths: Set<String>
            if operation.path.hasSuffix("/infos/read") {
                paths = Set(resources.values.filter { $0.path.hasSuffix("/infos") }.map(\.path))
            } else if isCommission, item != nil {
                let relatedPaths = resources.values.filter { $0.path.hasSuffix("/related") }.map(\.path)
                paths = Set(["/api/commissions", "/api/commissions/\(operation.localID)"] + (parent.map { [$0] } ?? []) + relatedPaths)
            } else if let parent, parts.count >= 4 {
                paths = [parent + "/" + parts[3]]
            } else { continue }
            for key in paths.flatMap({ keysByPath[$0] ?? [] }) {
                guard let resource = result[key] else { continue }
                var payload = try changedPayloads[key] ?? object(resource.data)
                if isCommission, let item {
                    let priorityOnly = operation.path.hasSuffix("/priority")
                    if resource.path == "/api/commissions" {
                        var items = payload["items"] as? [[String: Any]] ?? []
                        if priorityOnly {
                            for index in items.indices where (items[index]["id"] as? Int) == (item["id"] as? Int) {
                                items[index]["is_high_priority"] = false
                            }
                        } else {
                            items.removeAll { ($0["id"] as? Int) == (item["id"] as? Int) }
                            items.insert(item, at: 0)
                        }
                        payload["items"] = items
                    } else if resource.path == parent || resource.path == "/api/commissions/\(operation.localID)" {
                        if priorityOnly, var current = payload["item"] as? [String: Any] {
                            current["is_high_priority"] = false
                            payload["item"] = current
                        } else {
                            payload["item"] = item
                        }
                    } else if resource.path.hasSuffix("/related") {
                        var items = payload["items"] as? [[String: Any]] ?? []
                        for index in items.indices where (items[index]["commission"] as? [String: Any])?["id"] as? Int == item["id"] as? Int {
                            if priorityOnly, var current = items[index]["commission"] as? [String: Any] {
                                current["is_high_priority"] = false
                                items[index]["commission"] = current
                            } else {
                                items[index]["commission"] = item
                            }
                        }
                        payload["items"] = items
                    }
                } else if let parent, parts.count >= 4, resource.path.hasPrefix(parent + "/") || operation.path.hasSuffix("/infos/read") {
                    let section = parts[3]
                    if resource.path == parent + "/" + section || (section == "infos" && operation.path.hasSuffix("/read") && resource.path.hasSuffix("/infos")) {
                        var items = payload["items"] as? [[String: Any]] ?? []
                        let targetID = parts.count > 4 ? Int(parts[4]) : operation.localID
                        if section == "infos", operation.path.hasSuffix("/read") {
                            let requested = try object(operation.body)["items"] as? [[String: Any]] ?? []
                            for index in items.indices where requested.contains(where: {
                                $0["id"] as? String == items[index]["id"] as? String && $0["version"] as? Int == items[index]["version"] as? Int
                            }) {
                                items[index]["is_unread"] = false
                            }
                        } else if section == "materials", operation.path.hasSuffix("/cancel"),
                           let index = items.firstIndex(where: { ($0["id"] as? Int) == targetID }) {
                            items[index]["is_cancelled"] = true
                            items[index]["can_cancel"] = false
                        } else {
                            if section == "appointments", operation.method == "POST" {
                                for index in items.indices where items[index]["status"] as? String == "pending" { items[index]["status"] = "superseded" }
                            }
                            items.removeAll { value in
                                if let id = item?["id"] as? String { return (value["id"] as? String) == id }
                                return (value["id"] as? Int) == (item?["id"] as? Int ?? targetID)
                            }
                            if operation.method != "DELETE", let item {
                                let context = resource.query.first { $0.name == "context" }?.value
                                if section != "photos" || context == nil || context == "" || context == (item["context"] as? String) { items.insert(item, at: 0) }
                            }
                        }
                        payload["items"] = items
                    }
                }
                changedPayloads[key] = payload
            }
            if isCommission, let item, let id = item["id"] as? Int {
                let path = "/api/commissions/\(id)"
                if !operation.path.hasSuffix("/priority") || result[path] == nil {
                    if result[path] == nil { keysByPath[path, default: []].append(path) }
                    result[path] = CommissionOfflineResource(path: path, query: [], data: Data(), fetchedAt: .distantPast)
                    changedPayloads[path] = ["item": item]
                }
            }
        }
        for (key, payload) in changedPayloads {
            result[key]?.data = try data(payload)
        }
        return result
    }
}
