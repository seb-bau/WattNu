import Foundation
import Combine
import SwiftUI

@MainActor
final class LocalAppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var backendAddress: BackendAddress? {
        didSet {
            defaults.set(baseURLString, forKey: Keys.baseURLString)
        }
    }

    @Published var appearanceMode: AppAppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
        }
    }

    var baseURL: URL? { backendAddress?.url }
    var baseURLString: String { baseURL?.absoluteString ?? "" }

    var preferredColorScheme: ColorScheme? {
        appearanceMode.colorScheme
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedServer = defaults.string(forKey: Keys.baseURLString)
        self.backendAddress = BackendAddress(storedServer ?? "https://public.mach-ma.app")
        self.appearanceMode = AppAppearanceMode(rawValue: defaults.string(forKey: Keys.appearanceMode) ?? "system") ?? .system
        if let storedServer, let baseURL, storedServer != baseURL.absoluteString {
            defaults.set(baseURL.absoluteString, forKey: Keys.baseURLString)
        }
    }

    private enum Keys {
        static let baseURLString = "baseURLString"
        static let appearanceMode = "appearanceMode"
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system:
            return "System"
        case .light:
            return "Hell"
        case .dark:
            return "Dunkel"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}
