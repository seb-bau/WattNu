import Combine
import CryptoKit
import Foundation
import SwiftUI
import UIKit

@MainActor
final class InspectionCategoryIconStore: ObservableObject {
    static let shared = InspectionCategoryIconStore()
    typealias IconLoader = @MainActor (Int) async throws -> Data

    @Published private(set) var categories: [SafetyInspectionCategory] = []
    @Published private(set) var icons: [Int: Data] = [:]
    @Published private(set) var isReloading = false

    private struct Snapshot: Codable {
        var categories: [SafetyInspectionCategory]
        var icons: [Int: Data]
    }

    private let directory: URL
    private var accountKey: String?
    private var revision = 0
    private var pending: [Int: Task<Data, Error>] = [:]

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WattNu/InspectionCategoryIcons", isDirectory: true)
    }

    func bind(baseURL: URL, userId: Int?) {
        let key = userId.map { id in
            SHA256.hash(data: Data("\(baseURL.absoluteString)|\(id)".utf8))
                .map { String(format: "%02x", $0) }.joined()
        }
        guard key != accountKey else { return }
        revision += 1
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
        isReloading = false
        accountKey = key
        let saved = key.flatMap { try? Data(contentsOf: directory.appendingPathComponent($0 + ".json")) }
            .flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        categories = saved?.categories ?? []
        icons = saved?.icons ?? [:]
    }

    func image(for categoryId: Int) -> UIImage? {
        icons[categoryId].flatMap { UIImage(data: $0) }
    }

    func remember(_ items: [SafetyInspectionCategory]) {
        guard accountKey != nil else { return }
        var byId = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        for item in items where item.id > 0 { byId[item.id] = item }
        let updated = byId.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        if updated != categories {
            categories = updated
            try? persist()
        }
    }

    func loadCatalog(apiClient: APIClient) async throws {
        let requestedRevision = revision
        let items = try await apiClient.fetchInspectionCategories()
        guard requestedRevision == revision, !Task.isCancelled else { throw CancellationError() }
        remember(items)
    }

    func prepare(categories items: [SafetyInspectionCategory], apiClient: APIClient) async {
        await prepare(categories: items) { try await apiClient.downloadInspectionCategoryIcon(categoryId: $0) }
    }

    func prepare(categories items: [SafetyInspectionCategory], loadIcon: @escaping IconLoader) async {
        guard accountKey != nil, !isReloading else { return }
        let requestedRevision = revision
        remember(items)
        for category in items where category.id > 0 {
            guard requestedRevision == revision, !Task.isCancelled, !isReloading else { return }
            try? await load(category.id, force: false, loadIcon: loadIcon)
        }
    }

    func reload(apiClient: APIClient) async throws {
        let requestedRevision = revision
        let items = try await apiClient.fetchInspectionCategories()
        guard requestedRevision == revision, !Task.isCancelled else { throw CancellationError() }
        try await reload(categories: items) { try await apiClient.downloadInspectionCategoryIcon(categoryId: $0) }
    }

    func reload(categories items: [SafetyInspectionCategory], loadIcon: @escaping IconLoader) async throws {
        guard accountKey != nil, !isReloading else { throw CancellationError() }
        revision += 1
        let requestedRevision = revision
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
        isReloading = true
        defer { if requestedRevision == revision { isReloading = false } }
        remember(items)
        var failedCount = 0
        for category in items where category.id > 0 {
            guard requestedRevision == revision, !Task.isCancelled else { throw CancellationError() }
            do {
                try await load(category.id, force: true, loadIcon: loadIcon)
            } catch {
                if error.isRequestCancellation { throw error }
                failedCount += 1
            }
        }
        if failedCount > 0 { throw IconReloadError.failed(failedCount) }
    }

    private func load(_ categoryId: Int, force: Bool, loadIcon: @escaping IconLoader) async throws {
        if !force, icons[categoryId] != nil { return }
        let requestedRevision = revision
        let task: Task<Data, Error>
        if let existing = pending[categoryId] {
            task = existing
        } else {
            task = Task { try await loadIcon(categoryId) }
            pending[categoryId] = task
        }
        defer { if requestedRevision == revision { pending[categoryId] = nil } }
        let data = try await task.value
        guard requestedRevision == revision, !task.isCancelled else { throw CancellationError() }
        guard data.isEmpty || UIImage(data: data) != nil else { throw APIError.invalidResponse }
        icons[categoryId] = data
        try persist()
    }

    private func persist() throws {
        guard let accountKey else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(Snapshot(categories: categories, icons: icons))
            .write(to: directory.appendingPathComponent(accountKey + ".json"), options: .atomic)
    }
}

private enum IconReloadError: LocalizedError {
    case failed(Int)

    var errorDescription: String? {
        switch self {
        case .failed(let count):
            return "\(count) Kategorie-Symbole konnten nicht geladen werden. Bereits gespeicherte Symbole bleiben erhalten. Bitte mit einer Verbindung zum Server erneut versuchen."
        }
    }
}

struct InspectionCategoryIconView: View {
    @ObservedObject private var icons = InspectionCategoryIconStore.shared
    let categoryId: Int

    var body: some View {
        Group {
            if let image = icons.image(for: categoryId) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "folder").resizable().scaledToFit().foregroundStyle(.secondary)
            }
        }
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

struct InspectionCategoryLabel: View {
    let category: SafetyInspectionCategory

    var body: some View {
        HStack(spacing: 12) {
            InspectionCategoryIconView(categoryId: category.id)
            Text(category.name).fixedSize(horizontal: false, vertical: true)
        }
    }
}
