import Foundation

struct PlaygroundInspectionBlock: Codable, Hashable {
    let key: String
    let title: String
    let heading: String?
}

struct InspectionResultSection: Identifiable {
    let id: Int
    let title: String
    let blockKey: String?
    let equipmentId: Int?
    var results: [SafetyInspectionResult]

    static func sections(for job: SafetyInspectionJob) -> [Self] {
        let ordered = (job.results ?? []).sorted {
            if $0.positionIndex == $1.positionIndex { return $0.id < $1.id }
            return $0.positionIndex < $1.positionIndex
        }
        var sections: [Self] = []
        for result in ordered {
            let equipmentId = job.playground == nil ? nil : result.equipmentId
            let block = equipmentId == nil ? nil : result.playgroundBlock
            if let index = sections.indices.last,
               sections[index].equipmentId == equipmentId,
               sections[index].blockKey == block?.key,
               block != nil || sections[index].results.first?.sectionKey == result.sectionKey {
                sections[index].results.append(result)
            } else {
                sections.append(Self(
                    id: result.id,
                    title: block?.title ?? result.sectionTitle ?? "Prüfpunkte",
                    blockKey: block?.key,
                    equipmentId: equipmentId,
                    results: [result]
                ))
            }
        }
        return sections
    }

    var equipmentHeading: String? {
        guard let heading = results.first?.sectionTitle else { return nil }
        guard let label = results.first?.equipmentLabel else { return heading }
        if heading == label { return nil }
        let prefix = label + " – "
        return heading.hasPrefix(prefix) ? String(heading.dropFirst(prefix.count)) : heading
    }

    var blockTarget: InspectionNotPresentTarget? {
        guard let equipmentId, let blockKey else { return nil }
        return InspectionNotPresentTarget(
            id: .block(equipmentId, blockKey, id),
            equipmentLabel: results.first?.equipmentLabel ?? "Gerät \(equipmentId)",
            blockTitle: title, results: results
        )
    }

    var remainingCount: Int {
        results.filter {
            $0.excludedReason == nil && ($0.state == "not_checked" || !$0.completionIssues.isEmpty)
        }.count
    }
}

struct InspectionResultGroup: Identifiable {
    let id: Int
    let title: String
    let equipmentId: Int?
    var sections: [InspectionResultSection]

    static func groups(for job: SafetyInspectionJob) -> [Self] {
        var groups: [Self] = []
        var equipmentIndices: [Int: Int] = [:]
        for section in InspectionResultSection.sections(for: job) {
            var title = section.title
            if let equipmentId = section.equipmentId {
                if let index = equipmentIndices[equipmentId] {
                    groups[index].sections.append(section)
                    continue
                }
                equipmentIndices[equipmentId] = groups.count
                title = section.results.first?.equipmentLabel ?? "Gerät \(equipmentId)"
            }
            groups.append(Self(
                id: section.id, title: title, equipmentId: section.equipmentId, sections: [section]
            ))
        }
        return groups
    }

    var equipmentTarget: InspectionNotPresentTarget? {
        guard let equipmentId else { return nil }
        return InspectionNotPresentTarget(
            id: .equipment(equipmentId), equipmentLabel: title,
            blockTitle: nil, results: sections.flatMap(\.results)
        )
    }
}

struct InspectionNotPresentTarget: Identifiable, Equatable {
    enum Scope: Hashable {
        case equipment(Int)
        case block(Int, String, Int)
    }

    let id: Scope
    let equipmentLabel: String
    let blockTitle: String?
    let results: [SafetyInspectionResult]

    var isEquipment: Bool {
        if case .equipment = id { return true }
        return false
    }

    var actionTitle: String {
        isEquipment ? "Gerät nicht vorhanden" : "Alle nicht vorhanden"
    }

    var applicableResults: [SafetyInspectionResult] {
        results.filter { $0.excludedReason == nil && (isEquipment || $0.state == "not_checked") }
    }

    var candidates: [SafetyInspectionResult] {
        applicableResults.filter {
            $0.allowNotPresent && (!$0.requiresPhoto(for: "not_present") || !$0.photos.isEmpty)
        }
    }

    var canApply: Bool {
        candidates.contains { $0.state != "not_present" || !$0.completionIssues.isEmpty }
    }

    var replacements: [SafetyInspectionResult] {
        candidates.filter { $0.state != "not_checked" }
    }

    var requiresNotPresentNote: Bool {
        candidates.contains { $0.requiresNote(for: "not_present") }
    }

    func current(in job: SafetyInspectionJob) -> Self? {
        switch id {
        case .equipment(let equipmentId):
            return InspectionResultGroup.groups(for: job)
                .first { $0.equipmentId == equipmentId }?.equipmentTarget
        case .block(let equipmentId, let key, let firstId):
            return InspectionResultSection.sections(for: job)
                .first { $0.equipmentId == equipmentId && $0.blockKey == key && $0.id == firstId }?.blockTarget
        }
    }
}
