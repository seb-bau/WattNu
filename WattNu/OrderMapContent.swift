import CoreLocation
import Foundation

struct OrderMapCoordinateKey: Hashable {
    let latitude: Double
    let longitude: Double

    init(_ coordinate: CLLocationCoordinate2D) {
        let precision = 1_000_000.0
        latitude = (coordinate.latitude * precision).rounded() / precision
        longitude = (coordinate.longitude * precision).rounded() / precision
    }
}

struct OrderMapCounts: Equatable {
    var commissions = 0
    var inspections = 0
    var hasOverdueInspection = false

    var total: Int { commissions + inspections }

    var summary: String {
        var parts: [String] = []
        if commissions > 0 {
            parts.append(commissions == 1 ? "1 Auftrag" : "\(commissions) Aufträge")
        }
        if inspections > 0 {
            parts.append(inspections == 1 ? "1 Prüfung" : "\(inspections) Prüfungen")
        }
        return parts.joined(separator: " · ")
    }

    init(locations: [OrderMapLocation]) {
        for location in locations {
            commissions += location.commissions.count
            inspections += location.safetyInspections.count
            hasOverdueInspection = hasOverdueInspection || location.safetyInspections.contains(where: \.isOverdue)
        }
    }
}

struct OrderMapLocation: Identifiable, Equatable {
    let key: OrderMapCoordinateKey
    var commissions: [Commission] = []
    var safetyInspections: [SafetyInspectionJob] = []

    var id: String { "location:\(key.latitude):\(key.longitude)" }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: key.latitude, longitude: key.longitude)
    }

    var title: String {
        if commissions.count == 1 && safetyInspections.isEmpty {
            let commission = commissions[0]
            if commission.isEconomicUnitOrder {
                return [commission.objectDisplayTitle, commission.economicUnitDisplayName]
                    .compactMap { $0 }.joined(separator: " · ")
            }
            return commission.displayTitle
        }
        if safetyInspections.count == 1 && commissions.isEmpty {
            return safetyInspections[0].group.name
        }
        return OrderMapCounts(locations: [self]).summary
    }
}

struct OrderMapContent {
    let id = UUID()
    let locations: [OrderMapLocation]
    let points: [MapPoint]
    let counts: OrderMapCounts

    init(commissions: [Commission] = [], safetyInspections: [SafetyInspectionJob] = [], points: [MapPoint] = []) {
        var grouped: [OrderMapCoordinateKey: OrderMapLocation] = [:]
        grouped.reserveCapacity(commissions.count + safetyInspections.count)
        for commission in commissions {
            guard let coordinate = commission.coordinate, Self.isValid(coordinate) else { continue }
            let key = OrderMapCoordinateKey(coordinate)
            grouped[key, default: OrderMapLocation(key: key)].commissions.append(commission)
        }
        for job in safetyInspections {
            guard let coordinate = job.coordinate, Self.isValid(coordinate) else { continue }
            let key = OrderMapCoordinateKey(coordinate)
            grouped[key, default: OrderMapLocation(key: key)].safetyInspections.append(job)
        }
        locations = grouped.values.sorted {
            $0.key.latitude == $1.key.latitude
                ? $0.key.longitude < $1.key.longitude
                : $0.key.latitude < $1.key.latitude
        }
        self.points = points.filter { $0.coordinate != nil }
        counts = OrderMapCounts(locations: locations)
    }

    static func isValid(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude.isFinite && coordinate.longitude.isFinite && CLLocationCoordinate2DIsValid(coordinate)
    }
}

struct OrderMapInput: Equatable {
    let commissions: [Commission]
    let safetyInspections: [SafetyInspectionJob]
    let points: [MapPoint]
    let mode: MapDisplayMode
    let owner: CommissionOwnerFilter
    let status: SafetyInspectionListFilter
    let searchText: String
    let currentUserId: Int?

    func content() -> OrderMapContent {
        let selectedJobs = mode.showsInspections ? safetyInspections.filter { job in
            let matchesOwner: Bool
            switch owner {
            case .mine: matchesOwner = job.assignedUser?.id == currentUserId
            case .user(let userId): matchesOwner = job.assignedUser?.id == userId
            case .all: matchesOwner = true
            }
            return matchesOwner && status.matches(job) && job.matchesSearch(searchText)
        } : []
        return OrderMapContent(
            commissions: mode.showsCommissions ? commissions : [],
            safetyInspections: selectedJobs,
            points: mode.showsMapPoints ? points : []
        )
    }
}

enum MapDisplayMode: String, CaseIterable, Identifiable {
    case commissions
    case safetyInspections
    case all

    var id: String { rawValue }
    var showsCommissions: Bool { self != .safetyInspections }
    var showsInspections: Bool { self != .commissions }
    var showsMapPoints: Bool { self == .all }

    var label: String {
        switch self {
        case .commissions: return "Aufträge"
        case .safetyInspections: return "Prüfungen"
        case .all: return "Alles"
        }
    }
}
