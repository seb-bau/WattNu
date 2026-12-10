import Foundation
import Testing
@testable import WattNu

@MainActor
struct CommissionDetailTabOrderTests {
    private let defaults: [CommissionDetailSection] = [.order, .time, .infos, .photos, .materials, .history]

    private func config(_ value: String?) throws -> MobileConfig {
        let field = value.map { ",\"commission_detail_tab_order\":\($0)" } ?? ""
        return try JSONDecoder().decode(MobileConfig.self, from: Data("{\"password_login_enabled\":true\(field)}".utf8))
    }

    @Test func olderBackendsAndMissingConfigurationUseTheRequestedDefault() throws {
        #expect(CommissionDetailSection.allCases == defaults)
        #expect(try config(nil).commissionDetailTabOrder == nil)
        #expect(try config("null").commissionDetailTabOrder == nil)
    }

    @Test func validBackendOrderIsPreservedAcrossEncodingAndDecoding() throws {
        let value = try config("[\"infos\",\"order\",\"materials\",\"time\",\"history\",\"photos\"]")
        let expected: [CommissionDetailSection] = [.infos, .order, .materials, .time, .history, .photos]
        #expect(value.commissionDetailTabOrder?.sections == expected)
        let restored = try JSONDecoder().decode(MobileConfig.self, from: JSONEncoder().encode(value))
        #expect(restored == value)
        #expect(restored.commissionDetailTabOrder?.sections == expected)
        let payload = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        #expect(payload["commission_detail_tab_order"] as? [String] == ["infos", "order", "materials", "time", "history", "photos"])
    }

    @Test(arguments: [
        "[]", "{}", "true", "42", "\"order\"", "[\"order\"]",
        "[\"order\",\"time\",\"infos\",\"photos\",\"materials\",\"order\"]",
        "[\"order\",\"time\",\"infos\",\"photos\",\"materials\",\"unknown\"]",
        "[\"order\",\"time\",\"infos\",\"photos\",\"materials\",7]",
        "[\"order\",\"time\",\"infos\",\"photos\",\"materials\",\"history\",\"unknown\"]"
    ])
    func invalidOrdersKeepLoginWorkingAndAllTabsAvailable(value: String) throws {
        let result = try config(value)
        #expect(result.passwordLoginEnabled)
        #expect(result.commissionDetailTabOrder?.sections == defaults)
    }
}
