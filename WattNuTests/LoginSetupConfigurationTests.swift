import Foundation
import Testing
@testable import WattNu

@MainActor
struct LoginSetupConfigurationTests {
    @Test func serverNamesDefaultToHTTPSAndMicrosoftLogin() throws {
        let configuration = try LoginSetupConfiguration(code: """
        {"server":" Blabla.Example.org ","login_type":" Microsoft "}
        """)
        #expect(configuration.baseURL.absoluteString == "https://blabla.example.org")
        #expect(configuration.loginType == .microsoft)
    }

    @Test(arguments: ["", "http://", "HTTP://", "https://", "HtTpS://"])
    func manualAndScannedAddressesUseHTTPS(scheme: String) throws {
        let server = " \(scheme)backend.example.org:8443/MachMa/ "
        let expected = "https://backend.example.org:8443/MachMa/"
        let address = try #require(BackendAddress(server))
        #expect(address.url.absoluteString == expected)

        let configuration = try setup(server: server, loginType: "password")
        #expect(configuration.baseURL.absoluteString == expected)
        #expect(configuration.loginType == .password)
    }

    @Test(arguments: ["192.168.1.12:5000", "http://192.168.1.12:5000"])
    func storedServersAreUpgradedBeforeFirstUse(server: String) throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(server, forKey: "baseURLString")

        let settings = LocalAppSettings(defaults: defaults)
        #expect(settings.baseURL?.absoluteString == "https://192.168.1.12:5000")
        #expect(defaults.string(forKey: "baseURLString") == "https://192.168.1.12:5000")
    }

    @Test func manualSetupStoresOnlyTheHTTPSAddress() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = LocalAppSettings(defaults: defaults)
        settings.backendAddress = try #require(BackendAddress("http://server.example.org/Api"))

        #expect(settings.baseURLString == "https://server.example.org/Api")
        #expect(defaults.string(forKey: "baseURLString") == settings.baseURLString)
        #expect(LocalAppSettings(defaults: defaults).baseURL == settings.baseURL)
    }

    @Test(arguments: [
        "", "0123456789012", "https://example.org", "{}",
        "{\"server\":\"example.org\"}",
        "{\"server\":123,\"login_type\":\"microsoft\"}",
        "{\"server\":\"example.org\",\"login_type\":null}"
    ])
    func unrelatedOrIncompleteCodesAreRejected(code: String) {
        #expect(throws: LoginSetupError.self) {
            try LoginSetupConfiguration(code: code)
        }
    }

    @Test(arguments: ["", "outlook", "oauth", "https://example.org"])
    func unsupportedLoginTypesAreRejected(loginType: String) {
        #expect(throws: LoginSetupError.self) {
            try setup(server: "example.org", loginType: loginType)
        }
    }

    @Test(arguments: [
        "", "/", "https://", "http://", "http:/example.org", "https://http://example.org",
        "ftp://example.org", "msauth://example.org",
        "https://user:secret@example.org", "user@example.org",
        "https://example.org?login_type=microsoft", "https://example.org#login",
        "https://example.org:0", "https://example.org:65536",
        "https://example.org:invalid", "example .org", "example.org/with space",
        "example.org\n/other", "example.org\\other"
    ])
    func invalidOrAmbiguousServerAddressesAreRejected(server: String) {
        #expect(BackendAddress(server) == nil)
        #expect(throws: LoginSetupError.self) {
            try setup(server: server, loginType: "microsoft")
        }
    }

    @Test func microsoftConfigurationComesFromTheScannedServerWithoutCredentials() async throws {
        let networkSession = makeNetworkSession()
        defer { networkSession.invalidateAndCancel() }
        let configuration = try setup(server: "microsoft.setup.invalid/machma", loginType: "microsoft")
        let config = try await configuration.fetchMobileConfig(networkSession: networkSession)
        #expect(config.microsoft?.tenantId == "scanned-tenant")
        #expect(config.microsoft?.clientId == "scanned-client")
        #expect(config.passwordLoginEnabled == false)
    }

    @Test func passwordLoginUsesTheScannedServerConfiguration() async throws {
        let networkSession = makeNetworkSession()
        defer { networkSession.invalidateAndCancel() }
        let configuration = try setup(server: "http://password.setup.invalid/machma", loginType: "password")
        let config = try await configuration.fetchMobileConfig(networkSession: networkSession)
        #expect(config.passwordLoginEnabled)
        #expect(config.microsoft == nil)
    }

    @Test func unencryptedBackendRequestsAreRejectedBeforeSending() async throws {
        let networkSession = makeNetworkSession()
        defer { networkSession.invalidateAndCancel() }
        let url = try #require(URL(string: "http://password.setup.invalid/machma"))
        let client = APIClient(baseURL: url, session: networkSession)
        do {
            _ = try await client.fetchMobileConfig()
            Issue.record("Eine unverschlüsselte Anfrage wurde zugelassen.")
        } catch APIError.invalidBaseURL {
            return
        }
    }

    @Test(arguments: ["http", "https", "HTTPS", "ftp"])
    func backendRedirectsRequireHTTPS(scheme: String) async throws {
        let networkSession = makeNetworkSession()
        defer { networkSession.invalidateAndCancel() }
        let source = try #require(URL(string: "https://password.setup.invalid"))
        let target = try #require(URL(string: "\(scheme)://password.setup.invalid/machma"))
        let response = try #require(HTTPURLResponse(
            url: source, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString]
        ))
        let request = URLRequest(url: target)
        let expected = scheme.lowercased() == "https" ? request : nil
        await confirmation(expectedCount: 1) { completed in
            HTTPSRedirectDelegate().urlSession(
                networkSession,
                task: networkSession.dataTask(with: source),
                willPerformHTTPRedirection: response,
                newRequest: request
            ) { redirect in
                #expect(redirect == expected)
                completed()
            }
        }
    }

    @Test(arguments: ["microsoft", "password"])
    func disabledLoginMethodsDoNotFallBackToAnotherMethod(loginType: String) async throws {
        let networkSession = makeNetworkSession()
        defer { networkSession.invalidateAndCancel() }
        let configuration = try setup(server: "disabled.setup.invalid/machma", loginType: loginType)
        await #expect(throws: LoginSetupError.self) {
            try await configuration.fetchMobileConfig(networkSession: networkSession)
        }
    }

    @Test func failedServerConfigurationDoesNotStartAuthentication() async throws {
        let networkSession = makeNetworkSession()
        defer { networkSession.invalidateAndCancel() }
        let configuration = try setup(server: "failure.setup.invalid/machma", loginType: "microsoft")
        await #expect(throws: APIError.self) {
            try await configuration.fetchMobileConfig(networkSession: networkSession)
        }
    }

    private func setup(server: String, loginType: String) throws -> LoginSetupConfiguration {
        let payload = try JSONEncoder().encode(["server": server, "login_type": loginType])
        return try LoginSetupConfiguration(code: String(decoding: payload, as: UTF8.self))
    }

    private func makeNetworkSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LoginSetupURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class LoginSetupURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(".setup.invalid") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              url.scheme == "https",
              url.path == "/machma/api/mobile/config",
              request.httpMethod == "GET",
              request.value(forHTTPHeaderField: "Authorization") == nil,
              request.httpBody == nil else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let payload: String
        switch url.host {
        case "microsoft.setup.invalid":
            payload = """
            {"password_login_enabled":false,"microsoft":{"tenant_id":"scanned-tenant","client_id":"scanned-client","redirect_uri":"msauth.example.invalid://auth","scopes":["User.Read"]}}
            """
        case "password.setup.invalid":
            payload = "{\"password_login_enabled\":true}"
        default:
            payload = "{\"password_login_enabled\":false}"
        }

        guard let response = HTTPURLResponse(
            url: url,
            statusCode: url.host == "failure.setup.invalid" ? 503 : 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
