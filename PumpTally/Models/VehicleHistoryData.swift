import Foundation
import SwiftData

enum HistorySortOrder: String, CaseIterable, Sendable {
    case dateDescending = "Newest First"
    case dateAscending = "Oldest First"
    case costHighest = "Highest Cost"
    case costLowest = "Lowest Cost"

    var displayName: String {
        switch self {
        case .dateDescending: return String(localized: "Newest First")
        case .dateAscending: return String(localized: "Oldest First")
        case .costHighest: return String(localized: "Highest Cost")
        case .costLowest: return String(localized: "Lowest Cost")
        }
    }
}

/// Date sorting reuses the source order. Cost sorting and search strings are
/// built on first use and reused for the life of that source.
struct HistoryRecordsIndex: Sendable {
    private struct SearchNumbers: Sendable {
        let displayedCost: String
        let displayedOdometer: String
        let plainCost: String
        let plainOdometer: String

        func contains(_ query: String) -> Bool {
            displayedCost.contains(query) || displayedOdometer.contains(query)
                || plainCost.contains(query) || plainOdometer.contains(query)
        }
    }
    private let records: [FuelingHistoryRecord]
    private let displayUnit: UnitSystem
    private var searchNumbers: (locale: Locale, values: [SearchNumbers])?
    private var costAscending: [Int]?

    init(chronologicalRecords: [FuelingHistoryRecord], displayUnit: UnitSystem) {
        records = chronologicalRecords
        self.displayUnit = displayUnit
    }

    mutating func positions(searchText: String, sortOrder: HistorySortOrder, locale: Locale = .current) -> [Int] {
        let ordered: [Int]
        switch sortOrder {
        case .dateAscending:
            ordered = Array(records.indices)
        case .dateDescending:
            ordered = Array(records.indices.reversed())
        case .costLowest, .costHighest:
            let ascending =
                costAscending
                ?? records.indices.sorted {
                    let left = records[$0].values.totalCost
                    let right = records[$1].values.totalCost
                    if left != right { return left < right }
                    return $0 < $1
                }
            costAscending = ascending
            ordered = sortOrder == .costLowest ? ascending : Array(ascending.reversed())
        }
        guard !searchText.isEmpty else { return ordered }
        let numbers: [SearchNumbers]
        if let cached = searchNumbers, cached.locale == locale {
            numbers = cached.values
        } else {
            let odometerStyle = FuelingHistoryRecord.odometerStyle(locale: locale)
            numbers = records.map { record in
                let cost = record.values.totalCost
                let odometer = displayUnit.distanceValue(record.values.odometer, from: record.storageUnit)
                return SearchNumbers(
                    displayedCost: Self.normalizedNumber(cost.currencyFormatted(locale: locale)),
                    displayedOdometer: Self.normalizedNumber(odometer.formatted(odometerStyle)),
                    plainCost: String(format: "%.2f", cost),
                    plainOdometer: String(format: "%.0f", odometer))
            }
            searchNumbers = (locale, numbers)
        }
        let query = Self.normalizedNumber(searchText)
        return ordered.filter { position in
            records[position].values.notes?.localizedCaseInsensitiveContains(searchText) == true
                || numbers[position].contains(query)
        }
    }

    private static func normalizedNumber(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .lowercased()
    }
}

/// Stored measurements remain exact; views convert only while displaying them.
struct FuelingHistoryRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let values: FuelingRecordValues
    let storageUnit: UnitSystem
    let previousOdometer: Double
    let distanceDriven: Double
    let cachedEfficiency: Double?
    let hasIntervalCache: Bool

    init(record: FuelingRecord, storageUnit: UnitSystem) {
        id = record.id
        values = FuelingRecordValues(record: record)
        self.storageUnit = storageUnit
        previousOdometer = record.getPreviousOdometer()
        distanceDriven = record.getDistanceDriven()
        cachedEfficiency = record.cachedEfficiency
        hasIntervalCache = record.cachedPreviousOdometer != nil && record.cachedDistanceDriven != nil
    }

    static func odometerStyle(locale: Locale) -> FloatingPointFormatStyle<Double> {
        .number.locale(locale).precision(.fractionLength(0))
    }

    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        OdometerChronologyValidator.areInIncreasingOrder(
            lhsDate: lhs.values.date, lhsOdometer: lhs.values.odometer, lhsID: lhs.id,
            rhsDate: rhs.values.date, rhsOdometer: rhs.values.odometer, rhsID: rhs.id)
    }
}

struct VehicleHistoryIdentifiers: Sendable {
    let vehicle: PersistentIdentifier
    let records: Set<PersistentIdentifier>
}

/// The vehicle's cached statistics, in storage units, read in the same pass as
/// its records so the dashboard shows one consistent snapshot.
struct VehicleHistoryTotals: Equatable, Sendable {
    var spent = 0.0
    var distance = 0.0
    var fuel = 0.0
    var averageEfficiency = 0.0
    var averageFillUpCost = 0.0
}

struct VehicleHistorySource: Sendable {
    let records: [FuelingHistoryRecord]
    let storageUnit: UnitSystem
    let displayUnit: UnitSystem
    let averageEfficiency: Double
    let totals: VehicleHistoryTotals
    let identifiers: VehicleHistoryIdentifiers
}

struct VehicleHistoryPresentation: Sendable {
    let version: UUID
    let storageUnit: UnitSystem
    let displayUnit: UnitSystem
    let totals: VehicleHistoryTotals
    let recordCount: Int
    let baselineRecordID: UUID?
    let latestRecord: FuelingHistoryRecord?
    let latestEfficiency: Double
    let averageCostPerDistance: Double
    let chartData: PrecomputedChartData
    let identifiers: VehicleHistoryIdentifiers?
}
