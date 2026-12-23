#if DEBUG
import SwiftUI
import Combine

struct ListRefreshLayoutTestView: View {
    @StateObject private var model = ListRefreshLayoutTestModel()
    @StateObject private var navigation = AppNavigationStore()
    @StateObject private var location = LocationStore()
    @ObservedObject private var backend = ListRefreshTestBackend.shared
    @State private var isPrepared = false
    @State private var showsInspectionOptions = false

    var body: some View {
        Group {
            if !isPrepared {
                ProgressView("Testansicht wird vorbereitet …")
            } else if model.mode == "commissions" {
                CommissionListView()
            } else {
                SafetyInspectionListView()
            }
        }
        .environmentObject(model.session)
        .environmentObject(model.session.inspectionStore)
        .environmentObject(model.session.commissionStore)
        .environmentObject(navigation)
        .environmentObject(location)
        .environmentObject(PushNotificationManager.shared)
        .safeAreaInset(edge: .bottom) {
            let count = model.mode == "commissions" ? backend.commissionRequests : backend.inspectionRequests
            HStack {
                Text("Listenabfragen: \(count)")
                    .font(.caption)
                    .accessibilityIdentifier("layout.listRequests")
                    .accessibilityValue("\(count)")
                Spacer()
                if backend.inspectionDetails != nil {
                    Button("Einstellungen") { showsInspectionOptions = true }
                        .accessibilityIdentifier("layout.inspectionOptions")
                        .sheet(isPresented: $showsInspectionOptions) {
                            Form {
                                Section("Prüfungen") { InspectionDisplayOptions() }
                                Button("Fertig") { showsInspectionOptions = false }
                            }
                        }
                }
                Button("Serverdaten ändern") {
                    backend.dataRevision = 2
                }
                .accessibilityIdentifier("layout.updateServer")
            }
            .padding(8)
            .background(.bar)
        }
        .task {
            guard !isPrepared else { return }
            UserPreferencesStore.shared.values = SavedUserPreferences()
            UserPreferencesStore.shared.inspectionCategoriesAsFolders = model.mode == "categories"
            isPrepared = true
        }
    }
}

@MainActor
private final class ListRefreshLayoutTestModel: ObservableObject {
    let session: SessionStore
    let mode: String

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        mode = arguments.contains("--categories") ? "categories" : arguments.contains("--inspections") ? "inspections" : "commissions"
        ListRefreshTestBackend.shared.reset(startsEmpty: arguments.contains("--empty-lists"))
        ListRefreshTestBackend.shared.dataRevision = 1
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ListRefreshTestURLProtocol.self]
        let networkSession = URLSession(configuration: configuration)
        let client = APIClient(baseURL: URL(string: "https://refresh-\(UUID().uuidString.lowercased()).example.invalid")!, session: networkSession)
        let session = SessionStore(apiClient: client)
        session.inspectionStore.stop()
        session.commissionStore.stop()
        session.user = InspectionCategoryLayoutFixtures.user
        client.accessToken = "layout-test"
        client.safetyInspectionStore = nil
        client.commissionStore = nil
        if arguments.contains("--inspection-navigation") {
            let jobs = try! InspectionCategoryLayoutFixtures.navigationJobs()
            let items = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(jobs))
            ListRefreshTestBackend.shared.inspectionDetails = try! JSONSerialization.data(
                withJSONObject: ["items": items, "unavailable_ids": []]
            )
            session.inspectionStore.setActive(false)
            try! session.inspectionStore.bind(
                user: session.user, baseURL: client.baseURL, token: client.accessToken, session: networkSession
            )
            client.safetyInspectionStore = session.inspectionStore
        }
        self.session = session
    }
}

@MainActor
final class ListRefreshTestBackend: ObservableObject {
    static let shared = ListRefreshTestBackend()
    @Published private(set) var commissionRequests = 0
    @Published private(set) var inspectionRequests = 0
    @Published private(set) var userRequests = 0
    @Published var dataRevision: Int?
    var connectionError: URLError?
    var inspectionDetails: Data?
    private var startsEmpty = false

    func reset(startsEmpty: Bool = false) {
        commissionRequests = 0
        inspectionRequests = 0
        userRequests = 0
        dataRevision = nil
        connectionError = nil
        inspectionDetails = nil
        self.startsEmpty = startsEmpty
    }

    func response(for request: URLRequest) throws -> Data {
        if let connectionError { throw connectionError }
        let path = request.url?.path ?? ""
        var items: [[String: Any]] = []
        if path == "/api/commissions" {
            commissionRequests += 1
            let revision = dataRevision ?? commissionRequests
            if !startsEmpty || revision > 1 {
                items = [["id": 1, "title": "Auftrag Stand \(revision)", "local_status": "open", "positions": [], "assigned_user": try user(), "is_own": true, "can_edit": true, "is_actionable": true]]
            }
        } else if path == "/api/safety-inspections" {
            inspectionRequests += 1
            if ProcessInfo.processInfo.arguments.contains("--inspection-navigation"), let inspectionDetails {
                return inspectionDetails
            }
            let revision = dataRevision ?? inspectionRequests
            if !startsEmpty || revision > 1 {
                let job = try InspectionCategoryLayoutFixtures.jobs()[0]
                var item = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as! [String: Any]
                var object = item["object"] as! [String: Any]
                object["address"] = "Prüfstand \(revision)"
                item["object"] = object
                var template = item["template"] as! [String: Any]
                template["category"] = ["id": 1, "name": "Kategorie Stand \(revision)"]
                item["template"] = template
                items = [item]
            }
        } else if path == "/api/safety-inspections/offline-details", let inspectionDetails {
            return inspectionDetails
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
