import Foundation
import Testing
@testable import WattNu

@MainActor
struct CommissionContactsTests {
    private func contact(_ fields: [String: Any] = [:]) throws -> CommissionContactItem {
        let payload: [String: Any] = ["person_id": 50, "name": "Mieter", "additional_numbers": [String]()]
            .merging(fields) { _, value in value }
        return try JSONDecoder().decode(CommissionContactItem.self, from: JSONSerialization.data(withJSONObject: payload))
    }

    @Test func multiplePreferredPhoneIDsRemainDistinctAndSortStablyBeforeOtherNumbers() throws {
        let item = try contact(["phones": [
            ["id": 1, "type_id": 1, "number": "0123", "comment": "Abends"],
            ["id": 2, "type_id": 3, "number": "0123", "is_preferred": true],
            ["id": 3, "type_id": 1, "number": "0456", "is_preferred": true],
            ["id": 4, "type_id": 1, "number": "0789", "is_preferred": false]
        ]])
        #expect(item.hasPreferredPhone)
        #expect(item.orderedPhones.map(\.id) == [2, 3, 1, 4])
        #expect(item.phones?.first?.preferred == false)
        #expect(item.phones?.first?.comment == "Abends")
        #expect(item.orderedPhones.first?.title == "Mobil")
        #expect(item.orderedPhones.first?.number == "0123")
        let restored = try JSONDecoder().decode(CommissionContactItem.self, from: JSONEncoder().encode(item))
        #expect(restored == item)
        #expect(restored.orderedPhones.map(\.id) == [2, 3, 1, 4])
    }

    @Test func preferredPeopleAndApartmentsSortFirstWithoutChangingLegacyContacts() throws {
        let ordinary = try contact(["person_id": 51, "name": "Anna", "use_unit_id": 2, "use_unit_number": "2"])
        let preferred = try contact(["name": "Zara", "use_unit_id": 2, "use_unit_number": "2", "phones": [
            ["id": 1, "type_id": 3, "number": "0171", "is_preferred": true]
        ]])
        let otherUnit = try contact(["person_id": 52, "use_unit_id": 1, "use_unit_number": "1"])
        let groups = CommissionContactGroup.groups(from: [ordinary, otherUnit, preferred])
        #expect(groups.map(\.title) == ["Wohnung 2", "Wohnung 1"])
        #expect(groups.first?.contacts.map(\.personId) == [50, 51])
        #expect(ordinary.phones == nil)
        #expect(!ordinary.hasPreferredPhone)
        #expect(ordinary.orderedPhones.isEmpty)
    }

    @Test func legacyContactPayloadsRemainReadableWithoutApartmentMetadata() throws {
        let item = try contact()
        #expect(item.id == "50")
        #expect(item.useUnitId == nil)
        #expect(item.isFutureContract == nil)
        let groups = CommissionContactGroup.groups(from: [item])
        #expect(groups.count == 1)
        #expect(groups.first?.title == nil)
        #expect(groups.first?.contacts.first?.id == item.id)
    }

    @Test func buildingContactsAreGroupedByApartmentAndSortedByApartmentNumber() throws {
        let upper = try contact(["use_unit_id": 10, "use_unit_number": "10", "use_unit_location": "2. OG · rechts", "license_agreement_id": 100])
        let lower = try contact(["use_unit_id": 2, "use_unit_number": "2", "use_unit_location": "EG · links", "license_agreement_id": 200])
        let coTenant = try contact(["person_id": 51, "use_unit_id": 2, "use_unit_number": "2", "use_unit_location": "EG · links", "license_agreement_id": 200])

        let groups = CommissionContactGroup.groups(from: [upper, lower, coTenant])

        #expect(groups.map(\.title) == ["Wohnung 2", "Wohnung 10"])
        #expect(groups.map(\.location) == ["EG · links", "2. OG · rechts"])
        #expect(groups.map { $0.contacts.count } == [2, 1])
    }

    @Test func currentAndFutureContractsForTheSamePersonHaveDistinctStableIdentities() throws {
        let current = try contact(["use_unit_id": 2, "license_agreement_id": 200, "contract_start": "2020-01-01", "is_future_contract": false])
        let future = try contact(["use_unit_id": 2, "license_agreement_id": 201, "contract_start": "2030-01-01", "is_future_contract": true])
        let otherUnit = try contact(["use_unit_id": 3, "license_agreement_id": 200])

        #expect(Set([current.id, future.id, otherUnit.id]).count == 3)
        #expect(future.contractStart == "2030-01-01")
        #expect(future.isFutureContract == true)
        let groups = CommissionContactGroup.groups(from: [future, current])
        #expect(groups.first?.contacts.map(\.id) == [current.id, future.id])
    }

    @Test func backendContactIdentityIsUsedWhenProvided() throws {
        let item = try contact(["contact_id": "2:200:50", "use_unit_id": 2, "license_agreement_id": 200])
        #expect(item.id == "2:200:50")
        let encoded = try JSONEncoder().encode(item)
        let restored = try JSONDecoder().decode(CommissionContactItem.self, from: encoded)
        #expect(restored == item)
    }
}
