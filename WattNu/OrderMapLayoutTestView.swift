#if DEBUG
import SwiftUI

enum OrderMapFixtures {
    static func job(_ id: Int, latitude: Double? = 51.61, longitude: Double? = 7.52, ownerId: Int? = 1, status: String = "planned", overdue: Bool = false, title: String? = nil, level: String = "building") throws -> SafetyInspectionJob {
        var object: [String: Any] = [
            "level": level, "economic_unit_erp_id": 7, "building_erp_id": id,
            "has_coordinates": latitude != nil && longitude != nil,
            "address": title ?? "Testweg \(id)", "location": title ?? "Prüfziel \(id)",
        ]
        object[level == "playground" ? "local_id" : "erp_id"] = id
        object["latitude"] = latitude
        object["longitude"] = longitude
        var fields: [String: Any] = [
            "id": id, "public_id": "map-job-\(id)", "status": status, "period_key": "map-\(id)",
            "period_start": "2026-12-01", "period_end": "2026-12-31", "due_from": "2026-12-01", "due_to": "2026-12-31",
            "warning_on": "2026-12-20", "missed_on": "2027-01-01", "is_due": true, "is_overdue": overdue,
            "is_terminal": false, "can_edit": true, "group": ["id": id, "name": title ?? "Kontrolle \(id)"],
            "template": ["id": 1, "name": "Prüfplan", "version": 1], "object": object,
            "progress": ["result_count": 1, "checked_count": 0, "defect_count": 0, "photo_count": 0],
        ]
        if let ownerId {
            fields["assigned_user"] = ["id": ownerId, "email": "test@example.invalid", "display_name": "Prüfer \(ownerId)", "is_admin": false, "is_foreman": false]
        }
        return try JSONDecoder().decode(SafetyInspectionJob.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    static func commission(_ id: Int, latitude: Double? = 51.61, longitude: Double? = 7.52) throws -> Commission {
        var fields: [String: Any] = ["id": id, "local_status": "open", "title": "Auftrag \(id)", "positions": []]
        fields["latitude"] = latitude
        fields["longitude"] = longitude
        return try JSONDecoder().decode(Commission.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    static func jobs(count: Int) throws -> [SafetyInspectionJob] {
        try (0..<count).map { index in
            try job(index + 1, latitude: 51.61 + Double(index / 50) * 0.00005, longitude: 7.52 + Double(index % 50) * 0.00008)
        }
    }

    static let point = MapPoint(id: 7, title: "Ladestation", description: "Zwei Ladepunkte", latitude: 51.6109, longitude: 7.5219, logoPath: nil)
}

struct OrderMapLayoutTestView: View {
    @StateObject private var session = SessionStore()
    @StateObject private var navigation = AppNavigationStore()
    @StateObject private var locationStore = LocationStore()
    @State private var jobs: [SafetyInspectionJob] = []
    @State private var commissions: [Commission] = []
    @State private var isPrepared = false
    @State private var navigationRequests: [URL] = []

    var body: some View {
        NavigationStack {
            if isPrepared {
                CommissionMapView(
                    commissions: commissions,
                    safetyInspections: jobs,
                    initialDisplayMode: .safetyInspections,
                    initialMapPoints: [OrderMapFixtures.point],
                    loadsRemoteData: false
                )
            } else {
                ProgressView("Testkarte wird vorbereitet …")
            }
        }
        .environmentObject(session)
        .environmentObject(session.inspectionStore)
        .environmentObject(navigation)
        .environmentObject(locationStore)
        .environment(\.openURL, OpenURLAction { url in
            navigationRequests.append(url)
            if url.scheme == "geo-navigation", ProcessInfo.processInfo.arguments.contains("--map-navigation-fallback") {
                return .discarded
            }
            return .handled
        })
        .overlay(alignment: .bottomLeading) {
            if !navigationRequests.isEmpty {
                Text("Navigationsanfragen: \(navigationRequests.count)")
                    .accessibilityIdentifier("map.navigationRequests")
                    .accessibilityValue(navigationRequests.map(\.absoluteString).joined(separator: "\n"))
            }
        }
        .task {
            guard !isPrepared else { return }
            session.user = AppUser(id: 1, email: "test@example.invalid", displayName: "Prüfer", craftsmanErpId: 1, isAdmin: false, isForeman: false)
            navigation.safetyInspectionOwnerFilter = .all
            navigation.safetyInspectionStatusFilter = .active
            navigation.safetyInspectionSearchText = ""
            let count = ProcessInfo.processInfo.arguments.contains("--map-point-details") ? 1 : 40
            jobs = try! OrderMapFixtures.jobs(count: count)
            commissions = try! (1...10).map { try OrderMapFixtures.commission($0) }
            isPrepared = true
        }
    }
}
#endif
