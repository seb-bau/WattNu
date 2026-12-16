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
            let block = job.playground != nil && result.equipmentId != nil ? result.playgroundBlock : nil
            if let index = sections.indices.last,
               sections[index].blockKey == block?.key,
               block == nil
                ? sections[index].results.first?.sectionKey == result.sectionKey
                : sections[index].equipmentId == result.equipmentId {
                sections[index].results.append(result)
            } else {
                sections.append(Self(
                    id: result.id,
                    title: block?.title ?? result.sectionTitle ?? "Prüfpunkte",
                    blockKey: block?.key,
                    equipmentId: result.equipmentId,
                    results: [result]
                ))
            }
        }
        return sections
    }

    var openResults: [SafetyInspectionResult] {
        results.filter { $0.excludedReason == nil && $0.state == "not_checked" }
    }

    var notPresentCandidates: [SafetyInspectionResult] {
        guard blockKey != nil else { return [] }
        return openResults.filter {
            $0.allowNotPresent && (!$0.requiresPhoto(for: "not_present") || !$0.photos.isEmpty)
        }
    }

    var requiresNotPresentNote: Bool {
        notPresentCandidates.contains { $0.requiresNote(for: "not_present") }
    }

    var remainingCount: Int {
        results.filter {
            $0.excludedReason == nil && ($0.state == "not_checked" || !$0.completionIssues.isEmpty)
        }.count
    }
}
