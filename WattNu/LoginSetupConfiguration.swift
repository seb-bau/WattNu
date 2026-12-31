import Foundation

struct LoginSetupConfiguration {
    enum LoginType: String {
        case microsoft
        case password
    }

    let backendAddress: BackendAddress
    var baseURL: URL { backendAddress.url }
    let loginType: LoginType

    init(code: String) throws {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(code.utf8)) else {
            throw LoginSetupError.invalidCode
        }

        guard let loginType = LoginType(rawValue: payload.loginType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
            throw LoginSetupError.unsupportedLoginType
        }

        guard let backendAddress = BackendAddress(payload.server, lowercaseHost: true) else {
            throw LoginSetupError.invalidServer
        }

        self.backendAddress = backendAddress
        self.loginType = loginType
    }

    func fetchMobileConfig(networkSession: URLSession = .shared) async throws -> MobileConfig {
        let config = try await APIClient(baseURL: baseURL, session: networkSession).fetchMobileConfig()
        switch loginType {
        case .microsoft:
            guard config.microsoft != nil else {
                throw LoginSetupError.loginTypeUnavailable(loginType)
            }
        case .password:
            guard config.passwordLoginEnabled else {
                throw LoginSetupError.loginTypeUnavailable(loginType)
            }
        }
        return config
    }

    private struct Payload: Decodable {
        let server: String
        let loginType: String

        enum CodingKeys: String, CodingKey {
            case server
            case loginType = "login_type"
        }
    }
}

enum LoginSetupError: LocalizedError {
    case invalidCode
    case invalidServer
    case unsupportedLoginType
    case loginTypeUnavailable(LoginSetupConfiguration.LoginType)

    var errorDescription: String? {
        switch self {
        case .invalidCode:
            return "Dieser QR-Code enthält keine gültige Server- und Anmeldekonfiguration."
        case .invalidServer:
            return "Der QR-Code enthält keine gültige Serveradresse."
        case .unsupportedLoginType:
            return "Die Anmeldeart im QR-Code wird nicht unterstützt."
        case .loginTypeUnavailable(.microsoft):
            return "Die Microsoft-Anmeldung ist auf diesem Server nicht verfügbar."
        case .loginTypeUnavailable(.password):
            return "Die Kennwort-Anmeldung ist auf diesem Server nicht verfügbar."
        }
    }
}
