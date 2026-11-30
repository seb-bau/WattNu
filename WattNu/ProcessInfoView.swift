import Combine
import Foundation
import SwiftUI
import UserNotifications

struct ProcessInfoMessage: Decodable, Identifiable, Equatable {
    let id: String
    let processErpId: Int
    let body: String
    let authorName: String?
    let direction: String
    let date: String?
    let createdAt: String
    let version: Int
    let state: String
    let mailState: String
    var isUnread: Bool
    let readReceipts: [ProcessInfoReadReceipt]?

    var isMine: Bool {
        direction == "craftsman"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case processErpId = "process_erp_id"
        case body
        case authorName = "author_name"
        case direction
        case date
        case createdAt = "created_at"
        case version
        case state
        case mailState = "mail_state"
        case isUnread = "is_unread"
        case readReceipts = "read_receipts"
    }
}

struct ProcessInfoListResponse: Decodable {
    let items: [ProcessInfoMessage]
    let syncError: String?

    enum CodingKeys: String, CodingKey {
        case items
        case syncError = "sync_error"
    }
}

struct ProcessInfoUnreadSummary: Decodable {
    let total: Int
    let byCommission: [String: Int]

    enum CodingKeys: String, CodingKey {
        case total
        case byCommission = "by_commission"
    }
}

struct ProcessInfoCreateRequest: Encodable {
    let requestId: String
    let body: String

    enum CodingKeys: String, CodingKey {
        case requestId = "request_id"
        case body
    }
}

struct ProcessInfoReadReceipt: Decodable, Equatable {
    let readerName: String
    let readerKind: String
    let readerId: Int?
    let isRead: Bool
    let readAt: String?

    enum CodingKeys: String, CodingKey {
        case readerName = "reader_name"
        case readerKind = "reader_kind"
        case readerId = "reader_id"
        case isRead = "is_read"
        case readAt = "read_at"
    }
}

struct ProcessInfoVisibleItem: Codable {
    let id: String
    let version: Int
}

struct ProcessInfoReadRequest: Encodable {
    let items: [ProcessInfoVisibleItem]
}

struct ProcessInfoReadAllResponse: Decodable {
    let summary: ProcessInfoUnreadSummary
    let readItems: [ProcessInfoVisibleItem]

    enum CodingKeys: String, CodingKey {
        case summary
        case readItems = "read_items"
    }
}

@MainActor
final class ProcessInfoStore: ObservableObject {
    static let shared = ProcessInfoStore()

    @Published private(set)
    var unreadTotal = 0

    @Published private(set)
    var unreadByCommission: [Int: Int] = [:]

    @Published private(set)
    var requestedCommissionId: Int?

    private var revision = 0
    private var readAllRequest: UUID?

    @Published private(set) var isMarkingAllRead = false

    init() {
    }

    func refresh(
        apiClient: APIClient
    ) async {
        guard readAllRequest == nil else { return }
        revision += 1
        let expected = revision
        let baseURL = apiClient.baseURL
        let token = apiClient.accessToken
        do {
            let summary = try await apiClient.fetchProcessInfoUnreadSummary()
            guard !Task.isCancelled, revision == expected,
                  apiClient.baseURL == baseURL, apiClient.accessToken == token else { return }
            apply(summary)
        } catch {
            if error is CancellationError {
                return
            }
        }
    }

    func markRead(commissionId: Int, items: [ProcessInfoVisibleItem], apiClient: APIClient) async throws {
        revision += 1
        let expected = revision
        let baseURL = apiClient.baseURL
        let token = apiClient.accessToken
        let summary = try await apiClient.markProcessInfosRead(commissionId: commissionId, items: items)
        guard !Task.isCancelled, apiClient.baseURL == baseURL, apiClient.accessToken == token else {
            throw CancellationError()
        }
        if revision == expected, readAllRequest == nil { apply(summary) }
    }

    func markAllRead(apiClient: APIClient) async throws -> ProcessInfoReadAllResponse {
        guard readAllRequest == nil else { throw CancellationError() }
        let requestID = UUID()
        readAllRequest = requestID
        isMarkingAllRead = true
        revision += 1
        let baseURL = apiClient.baseURL
        let token = apiClient.accessToken
        defer {
            if readAllRequest == requestID {
                readAllRequest = nil
                isMarkingAllRead = false
            }
        }
        let response = try await apiClient.markAllProcessInfosRead()
        guard !Task.isCancelled, readAllRequest == requestID,
              apiClient.baseURL == baseURL, apiClient.accessToken == token else {
            throw CancellationError()
        }
        apply(response.summary)
        return response
    }

    func apply(
        _ summary: ProcessInfoUnreadSummary
    ) {
        revision += 1
        unreadTotal = summary.total

        unreadByCommission = Dictionary(
            uniqueKeysWithValues:
                summary.byCommission.compactMap {
                    key, value in

                    guard let commissionId = Int(
                        key
                    ) else {
                        return nil
                    }

                    return (
                        commissionId,
                        value
                    )
                }
        )

        UNUserNotificationCenter
            .current()
            .setBadgeCount(
                max(summary.total, 0)
            ) { _ in }
    }

    func unreadCount(
        commissionId: Int
    ) -> Int {
        unreadByCommission[
            commissionId
        ] ?? 0
    }

    func requestInfos(
        commissionId: Int
    ) {
        requestedCommissionId = (
            commissionId
        )
    }

    func consumeInfoRequest(
        commissionId: Int
    ) -> Bool {
        guard (
            requestedCommissionId
            == commissionId
        ) else {
            return false
        }

        requestedCommissionId = nil
        return true
    }

    func reset() {
        revision += 1
        readAllRequest = nil
        isMarkingAllRead = false
        unreadTotal = 0
        unreadByCommission = [:]
        requestedCommissionId = nil

        UNUserNotificationCenter
            .current()
            .setBadgeCount(0) { _ in }
    }
}

struct ProcessInfoView: View {
    @EnvironmentObject private var session:
        SessionStore

    @Environment(\.scenePhase)
    private var scenePhase

    let commissionId: Int
    let canSend: Bool
    let canMarkRead: Bool

    @ObservedObject private var store =
        ProcessInfoStore.shared

    @State private var messages:
        [ProcessInfoMessage] = []

    @State private var draft = ""

    @State private var requestId =
        UUID().uuidString.lowercased()

    @State private var isLoading = false
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var visibleMessageIds: Set<String> = []
    @State private var acknowledgedMessageVersions: Set<String> = []
    @State private var isMarkingRead = false

    var body: some View {
        VStack(spacing: 0) {
            if (
                isLoading
                && messages.isEmpty
            ) {
                ProgressView(
                    "Informationen werden geladen …"
                )
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
            } else if messages.isEmpty {
                ContentUnavailableView(
                    "Keine Informationen",
                    systemImage: "text.bubble",
                    description: Text(
                        "Für diesen Vorgang wurden "
                        + "noch keine Zusatzinformationen "
                        + "erfasst."
                    )
                )
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(
                                messages
                            ) { message in
                                ProcessInfoBubble(
                                    message: message
                                )
                                .id(message.id)
                                .onScrollVisibilityChange(threshold: 0.01) { isVisible in
                                    if isVisible {
                                        visibleMessageIds.insert(message.id)
                                        Task {
                                            await markVisibleMessagesRead()
                                        }
                                    } else {
                                        visibleMessageIds.remove(message.id)
                                    }
                                }
                                .task(id: message.version) {
                                    await markVisibleMessagesRead()
                                }
                            }
                        }
                        .padding()
                    }
                    .refreshable {
                        await loadMessages()
                    }
                    .onChange(
                        of: messages.count
                    ) { _, _ in
                        if let lastId =
                            messages.last?.id {
                            withAnimation {
                                proxy.scrollTo(
                                    lastId,
                                    anchor: .bottom
                                )
                            }
                        }
                    }
                }
            }

            Divider()

            HStack(
                alignment: .bottom,
                spacing: 10
            ) {
                TextField(
                    "Zusatzinformation",
                    text: $draft,
                    axis: .vertical
                )
                .lineLimit(1...5)
                .textFieldStyle(
                    .roundedBorder
                )

                Button {
                    Task {
                        await sendMessage()
                    }
                } label: {
                    if isSending {
                        ProgressView()
                    } else {
                        Image(
                            systemName:
                                "paperplane.fill"
                        )
                    }
                }
                .buttonStyle(
                    .borderedProminent
                )
                .disabled(
                    isSending
                    || draft
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty
                )
            }
            .padding()
            .background(.bar)
            .disabled(!canSend)
            if !canSend {
                Text("Dieser Auftrag ist schreibgeschützt. Vorhandene Zusatzinfos können weiterhin gelesen werden.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
        .refreshForCommissionChanges {
            await loadMessages(showLoading: false, refresh: false)
        }
        .refreshOnActivation(id: commissionId, refreshAction: { await loadMessages(showLoading: false) }) {
            await loadMessages()
        }
        .alert(
            "Fehler",
            isPresented: Binding(
                get: {
                    errorMessage != nil
                },
                set: { visible in
                    if !visible {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button(
                "OK",
                role: .cancel
            ) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func loadMessages(
        showLoading: Bool = true,
        refresh: Bool = true
    ) async {
        if showLoading {
            isLoading = true
        }

        defer {
            if showLoading {
                isLoading = false
            }
        }

        do {
            let response = try await session.apiClient.fetchProcessInfos(
                commissionId: commissionId,
                refresh: refresh
            )

            guard !Task.isCancelled else { return }
            if messages != response.items { messages = response.items }

            await store.refresh(apiClient: session.apiClient)
            await markVisibleMessagesRead()

            if let syncError = response.syncError,
               messages.isEmpty {
                errorMessage = syncError
            }
        } catch {
            if error.isRequestCancellation {
                return
            }

            errorMessage = error.localizedDescription
        }
    }
    
    private func markVisibleMessagesRead() async {
        guard canMarkRead, scenePhase == .active, !isMarkingRead else {
            return
        }

        isMarkingRead = true
        defer {
            isMarkingRead = false
        }

        while scenePhase == .active, !Task.isCancelled {
            let items = messages.filter {
                visibleMessageIds.contains($0.id)
                && $0.direction == "office"
                && ["pending", "failed", "uncertain", "synced"].contains($0.state)
                && !acknowledgedMessageVersions.contains(
                    "\($0.id):\($0.version)"
                )
            }
            .prefix(250)
            .map {
                ProcessInfoVisibleItem(
                    id: $0.id,
                    version: $0.version
                )
            }

            guard !items.isEmpty else {
                return
            }

            do {
                try await store.markRead(
                    commissionId: commissionId,
                    items: items,
                    apiClient: session.apiClient
                )

                for item in items {
                    acknowledgedMessageVersions.insert(
                        "\(item.id):\(item.version)"
                    )

                    if let index = messages.firstIndex(
                        where: {
                            $0.id == item.id
                            && $0.version == item.version
                        }
                    ) {
                        messages[index].isUnread = false
                    }
                }

            } catch {
                if !error.isRequestCancellation {
                    errorMessage = error.localizedDescription
                }
                return
            }
        }
    }

    private func sendMessage() async {
        let body = draft
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )

        guard canSend, !isSending, !body.isEmpty else {
            return
        }

        isSending = true

        defer {
            isSending = false
        }

        do {
            _ = try await session
                .apiClient
                .createProcessInfo(
                    commissionId:
                        commissionId,
                    requestId:
                        requestId,
                    body:
                        body
                )

            draft = ""
            requestId = UUID()
                .uuidString
                .lowercased()

            await loadMessages(
                showLoading: false
            )
        } catch {
            if error.isRequestCancellation {
                return
            }

            errorMessage = (
                error.localizedDescription
            )

            await loadMessages(
                showLoading: false
            )
        }
    }
}

private struct ProcessInfoBubble: View {
    let message: ProcessInfoMessage

    var body: some View {
        HStack {
            if message.isMine {
                Spacer(minLength: 44)
            }

            VStack(
                alignment: message.isMine ? .trailing : .leading,
                spacing: 5
            ) {
                Text(
                    message.authorName
                    ?? (message.isMine ? "Handwerker" : "Sachbearbeitung")
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Text(message.body)
                    .frame(
                        maxWidth: .infinity,
                        alignment: .leading
                    )

                HStack(spacing: 5) {
                    Text(displayDate)

                }
                .font(.caption2)
                .foregroundStyle(.secondary)

                if message.isMine {
                    ForEach(
                        Array((message.readReceipts ?? []).enumerated()),
                        id: \.offset
                    ) { entry in
                        Text(receiptText(entry.element))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(
                message.isMine
                ? Color.accentColor.opacity(0.17)
                : Color(.secondarySystemGroupedBackground)
            )
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
            )

            if !message.isMine {
                Spacer(minLength: 44)
            }
        }
    }
    
    private func receiptText(
        _ receipt: ProcessInfoReadReceipt
    ) -> String {
        guard receipt.readerId != nil else {
            return "\(receipt.readerName): Lesestatus nicht verfügbar"
        }

        guard receipt.isRead, let value = receipt.readAt else {
            return "\(receipt.readerName): Ungelesen"
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]

        let date = formatter.date(from: value)
            ?? ISO8601DateFormatter().date(from: value)

        guard let date else {
            return "\(receipt.readerName): Gelesen"
        }

        return "\(receipt.readerName): Gelesen am \(Self.displayDateFormatter.string(from: date))"
    }

    private var displayDate: String {
        if let value = message.date,
           let date =
            Self.dayFormatter.date(
                from: value
            ) {
            return Self
                .displayDayFormatter
                .string(from: date)
        }

        if let date =
            ISO8601DateFormatter()
                .date(
                    from: message.createdAt
                ) {
            return Self
                .displayDateFormatter
                .string(from: date)
        }

        return ""
    }

    private static let dayFormatter:
        DateFormatter = {
            let formatter =
                DateFormatter()
            formatter.locale = Locale(
                identifier: "de_DE"
            )
            formatter.dateFormat =
                "yyyy-MM-dd"
            return formatter
        }()

    private static let displayDayFormatter:
        DateFormatter = {
            let formatter =
                DateFormatter()
            formatter.locale = Locale(
                identifier: "de_DE"
            )
            formatter.dateStyle =
                .medium
            formatter.timeStyle =
                .none
            return formatter
        }()

    private static let displayDateFormatter:
        DateFormatter = {
            let formatter =
                DateFormatter()
            formatter.locale = Locale(
                identifier: "de_DE"
            )
            formatter.dateStyle =
                .medium
            formatter.timeStyle =
                .short
            return formatter
        }()
}
