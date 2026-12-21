import Foundation
import Testing
@testable import WattNu

@MainActor
struct PushPreferencesTests {
    @Test func inspectionCreationAndChangeEventsAreNotConfigurable() {
        let events = Set(AppPushEvent.allCases.map(\.rawValue))
        #expect(!events.contains("new_safety_inspection"))
        #expect(!events.contains("changed_safety_inspection"))
        #expect(events.contains("urgent_safety_defect"))
        #expect(events.contains("new_commission"))
    }

    @Test func availableEventsFollowBackendCapabilitiesAndKeepDisabledOptions() throws {
        let data = Data("""
        {
          "new_commission_enabled": true,
          "changed_commission_enabled": true,
          "events": {
            "urgent_safety_defect": true,
            "new_safety_inspection": true,
            "new_commission": false,
            "appointment_rejected": false,
            "changed_safety_inspection": true,
            "future_event": true
          }
        }
        """.utf8)
        let preferences = try JSONDecoder().decode(PushPreferences.self, from: data)
        #expect(preferences.availableEvents == [
            .newCommission, .appointmentRejected, .urgentSafetyDefect
        ])
        #expect(!preferences.isEnabled(.newCommission))
        #expect(!preferences.isEnabled(.appointmentRejected))
        #expect(preferences.isEnabled(.urgentSafetyDefect))
        #expect(!preferences.isEnabled(.appointmentAccepted))
        #expect(!preferences.isEnabled(.newProcessInfo))
    }

    @Test func emptyBackendCapabilitiesDoNotFallBackToLegacyFlags() {
        let preferences = PushPreferences(
            newCommissionEnabled: true, changedCommissionEnabled: true, events: [:]
        )
        #expect(preferences.availableEvents.isEmpty)
        for event in AppPushEvent.allCases {
            #expect(!preferences.isEnabled(event))
        }
    }

    @Test func legacyBackendWithoutEventsKeepsSupportedOptions() throws {
        let data = Data("""
        {"new_commission_enabled": false, "changed_commission_enabled": true}
        """.utf8)
        let preferences = try JSONDecoder().decode(PushPreferences.self, from: data)
        #expect(preferences.availableEvents == AppPushEvent.allCases)
        #expect(!preferences.isEnabled(.newCommission))
        #expect(preferences.isEnabled(.appointmentAccepted))
        #expect(preferences.isEnabled(.appointmentRejected))
        #expect(preferences.isEnabled(.commissionPriorityRaised))
        #expect(preferences.isEnabled(.newProcessInfo))
        #expect(preferences.isEnabled(.urgentSafetyDefect))
    }

    @Test func updatingAnEventPreservesCapabilitiesAndOtherValues() {
        let preferences = PushPreferences(
            newCommissionEnabled: false, changedCommissionEnabled: true,
            events: ["new_commission": false, "urgent_safety_defect": true, "future_event": false]
        )
        let updated = preferences.updating(.newCommission, enabled: true)
        #expect(updated.availableEvents == preferences.availableEvents)
        #expect(updated.isEnabled(.newCommission))
        #expect(updated.isEnabled(.urgentSafetyDefect))
        #expect(updated.events?["future_event"] == false)
        #expect(!preferences.isEnabled(.newCommission))
    }

    @Test func unsupportedEventsCannotBeAddedByAnOptimisticUpdate() {
        let preferences = PushPreferences(
            newCommissionEnabled: true, changedCommissionEnabled: true,
            events: ["urgent_safety_defect": true]
        )
        #expect(preferences.updating(.newCommission, enabled: true) == preferences)
        #expect(preferences.availableEvents == [.urgentSafetyDefect])
        #expect(!preferences.isEnabled(.newCommission))
    }

    @Test func updatingLegacyPreferencesKeepsAllSupportedOptionsVisible() {
        let preferences = PushPreferences(
            newCommissionEnabled: false, changedCommissionEnabled: true, events: nil
        )
        let updated = preferences.updating(.appointmentAccepted, enabled: false)
        #expect(updated.availableEvents == AppPushEvent.allCases)
        #expect(!updated.isEnabled(.newCommission))
        #expect(!updated.isEnabled(.appointmentAccepted))
        #expect(updated.isEnabled(.appointmentRejected))
        #expect(updated.isEnabled(.commissionPriorityRaised))
        #expect(updated.isEnabled(.newProcessInfo))
        #expect(updated.isEnabled(.urgentSafetyDefect))
    }
}
