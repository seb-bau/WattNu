#if DEBUG
import SwiftUI

struct ListRefreshLayoutTestView: View {
    @StateObject private var session: SessionStore
    @StateObject private var navigation = AppNavigationStore()
    @StateObject private var location = LocationStore()
    @State private var isPrepared = false
    private let mode: String

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        mode = arguments.contains("--categories") ? "categories" : arguments.contains("--inspections") ? "inspections" : "commissions"
        ListRefreshTestBackend.shared.reset(startsEmpty: arguments.contains("--empty-lists"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ListRefreshTestURLProtocol.self]
        let client = APIClient(baseURL: URL(string: "https://refresh-\(UUID().uuidString.lowercased()).example.invalid")!, session: URLSession(configuration: configuration))
        let session = SessionStore(apiClient: client)
        session.inspectionStore.stop()
        session.commissionStore.stop()
        session.user = InspectionCategoryLayoutFixtures.user
        client.accessToken = "layout-test"
        client.safetyInspectionStore = nil
        client.commissionStore = nil
        _session = StateObject(wrappedValue: session)
    }

    var body: some View {
        Group {
            if !isPrepared {
                ProgressView("Testansicht wird vorbereitet …")
            } else if mode == "commissions" {
                CommissionListView()
            } else {
                SafetyInspectionListView()
            }
        }
        .environmentObject(session)
        .environmentObject(session.inspectionStore)
        .environmentObject(session.commissionStore)
        .environmentObject(navigation)
        .environmentObject(location)
        .environmentObject(PushNotificationManager.shared)
        .task {
            guard !isPrepared else { return }
            UserPreferencesStore.shared.values = SavedUserPreferences()
            UserPreferencesStore.shared.inspectionCategoriesAsFolders = mode == "categories"
            isPrepared = true
        }
    }
}

@MainActor
final class ListRefreshTestBackend {
    static let shared = ListRefreshTestBackend()
    private(set) var commissionRequests = 0
    private(set) var inspectionRequests = 0
    private(set) var userRequests = 0
    var connectionError: URLError?
    private var startsEmpty = false

    func reset(startsEmpty: Bool = false) {
        commissionRequests = 0
        inspectionRequests = 0
        userRequests = 0
        connectionError = nil
        self.startsEmpty = startsEmpty
    }

    func response(for request: URLRequest) throws -> Data {
        if let connectionError { throw connectionError }
        let path = request.url?.path ?? ""
        var items: [[String: Any]] = []
        if path == "/api/commissions" {
            commissionRequests += 1
            if !startsEmpty || commissionRequests > 1 {
                items = [["id": 1, "title": "Auftrag Stand \(commissionRequests)", "local_status": "open", "positions": [], "assigned_user": try user(), "is_own": true, "can_edit": true, "is_actionable": true]]
            }
        } else if path == "/api/safety-inspections" {
            inspectionRequests += 1
            if !startsEmpty || inspectionRequests > 1 {
                let job = try InspectionCategoryLayoutFixtures.jobs()[0]
                var item = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as! [String: Any]
                var object = item["object"] as! [String: Any]
                object["address"] = "Prüfstand \(inspectionRequests)"
                item["object"] = object
                var template = item["template"] as! [String: Any]
                template["category"] = ["id": 1, "name": "Kategorie Stand \(inspectionRequests)"]
                item["template"] = template
                items = [item]
            }
        } else if path == "/api/commissions/users" || path == "/api/safety-inspections/users" {
            userRequests += 1
            var item = try user()
            item["display_name"] = "Benutzer Stand \(userRequests)"
            items = [item]
        }
        return try JSONSerialization.data(withJSONObject: ["items": items])
    }

    private func user() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(InspectionCategoryLayoutFixtures.user)) as! [String: Any]
    }
}

final class ListRefreshTestURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasPrefix("refresh-") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Task { @MainActor in
            do {
                let data = try ListRefreshTestBackend.shared.response(for: request)
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}
#endif
