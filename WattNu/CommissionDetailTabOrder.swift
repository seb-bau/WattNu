import Foundation

enum CommissionDetailSection: String, CaseIterable, Identifiable {
    case order = "Auftrag"
    case time = "Zeit"
    case infos = "Infos"
    case photos = "Fotos"
    case materials = "Lager"
    case history = "Verlauf"

    var id: String { rawValue }

    var configurationId: String {
        switch self {
        case .order: "order"
        case .time: "time"
        case .infos: "infos"
        case .photos: "photos"
        case .materials: "materials"
        case .history: "history"
        }
    }
}

struct CommissionDetailTabOrder: Codable, Equatable {
    let identifiers: [String]

    var sections: [CommissionDetailSection] {
        let defaults = CommissionDetailSection.allCases
        guard identifiers.count == defaults.count,
              Set(identifiers) == Set(defaults.map(\.configurationId)) else {
            return defaults
        }
        return identifiers.compactMap { identifier in
            defaults.first { $0.configurationId == identifier }
        }
    }

    init(identifiers: [String]) {
        self.identifiers = identifiers
    }

    init(from decoder: Decoder) throws {
        identifiers = (try? decoder.singleValueContainer().decode([String].self)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(identifiers)
    }
}
