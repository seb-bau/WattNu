import Foundation
import Testing
@testable import WattNu

@MainActor
struct TimeEntryPolicyTests {
    private func commission(status: String, completedAt: String? = nil) throws -> Commission {
        var fields: [String: Any] = ["id": 1, "local_status": status, "positions": []]
        if let completedAt { fields["completed_at"] = completedAt }
        let data = try CommissionOfflineJSON.data(fields)
        return try JSONDecoder().decode(Commission.self, from: data)
    }

    @Test func disabledLateRecordingBlocksAllCompletedStates() throws {
        for status in ["done", "awaiting_invoice", "tenant_charge_review"] {
            let item = try commission(status: status)
            #expect(!item.allowsNewTimeEntries(allowOnCompleted: false))
            #expect(item.allowsNewTimeEntries(allowOnCompleted: true))
        }
    }

    @Test func openAndReopenedCommissionsStillAllowTimeRecording() throws {
        for status in ["waiting_for_acceptance", "open", "in_progress", "completion_review"] {
            let item = try commission(status: status)
            #expect(item.allowsNewTimeEntries(allowOnCompleted: false))
        }
    }

    @Test func mobileConfigurationSupportsOlderBackendsAndTheDisabledPolicy() throws {
        let old = try JSONDecoder().decode(MobileConfig.self, from: Data("{\"password_login_enabled\":true}".utf8))
        #expect(old.allowTimeOnCompletedCommissions == nil)
        #expect(old.completedCommissionTimeDays == nil)
        let updated = try JSONDecoder().decode(MobileConfig.self, from: Data("{\"password_login_enabled\":true,\"allow_time_on_completed_commissions\":false}".utf8))
        #expect(updated.allowTimeOnCompletedCommissions == false)
    }

    @Test func dayLimitsIncludeTheLastGermanCalendarDayAcrossDaylightSavingChanges() throws {
        for (completedAt, lastMoment, nextDay) in [
            ("2026-10-24T22:30:00Z", "2026-11-01T22:59:59Z", "2026-11-01T23:00:00Z"),
            ("2026-03-28T23:30:00Z", "2026-04-05T21:59:59Z", "2026-04-05T22:00:00Z"),
        ] {
            for status in ["done", "awaiting_invoice", "tenant_charge_review"] {
                let item = try commission(status: status, completedAt: completedAt)
                let last = try #require(Formatters.commissionCreationDate(lastMoment))
                let next = try #require(Formatters.commissionCreationDate(nextDay))
                #expect(item.allowsNewTimeEntries(allowOnCompleted: true, maxDays: 7, at: last))
                #expect(!item.allowsNewTimeEntries(allowOnCompleted: true, maxDays: 7, at: next))
                #expect(!item.allowsNewTimeEntries(allowOnCompleted: false, maxDays: 7, at: last))
            }
        }
    }

    @Test func limitedRecordingNeedsACompletionDateWhileUnlimitedAndReopenedOrdersKeepWorking() throws {
        let missing = try commission(status: "done")
        let invalid = try commission(status: "done", completedAt: "ungültig")
        for item in [missing, invalid] {
            #expect(!item.allowsNewTimeEntries(allowOnCompleted: true, maxDays: 7))
            #expect(item.allowsNewTimeEntries(allowOnCompleted: true))
        }
        let reopened = try commission(status: "in_progress", completedAt: "2020-01-01T00:00:00Z")
        #expect(reopened.allowsNewTimeEntries(allowOnCompleted: false, maxDays: 7))
        let config = try JSONDecoder().decode(MobileConfig.self, from: Data("{\"password_login_enabled\":true,\"completed_commission_time_days\":7}".utf8))
        #expect(config.completedCommissionTimeDays == 7)
    }
}
