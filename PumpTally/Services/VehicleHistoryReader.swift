import Combine
import Foundation
import Observation
import SwiftData
import os

/// History and recovery reads use fresh contexts on SwiftData's native executor.
@ModelActor
actor ModelStoreReader {
    /// Keep the whole read on a detached worker, including native executor
    /// shortcuts that can otherwise execute synchronous work on the caller.
    static func read<Result: Sendable>(
        container: ModelContainer,
        _ operation: @escaping @Sendable (isolated ModelStoreReader) throws -> Result
    ) async throws -> Result {
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) {
            let reader = ModelStoreReader(modelContainer: container)
            return try await reader.perform(operation)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func perform<Result: Sendable>(
        _ operation: @Sendable (isolated ModelStoreReader) throws -> Result
    ) rethrows -> Result {
        modelContext.autosaveEnabled = false
        return try operation(self)
    }
}

extension ModelStoreReader {
    func readHistory(vehicleID: UUID) throws -> VehicleHistorySource {
        try Task.checkCancellation()
        var ownerQuery = FetchDescriptor<Vehicle>(predicate: #Predicate { $0.id == vehicleID })
        ownerQuery.fetchLimit = 1
        guard let vehicle = try modelContext.fetch(ownerQuery).first else {
            throw FuelingRecordEditingError.recordUnavailable
        }
        let storageUnit = vehicle.unitSystem
        let displayUnit = vehicle.displayUnitSystem
        let averageEfficiency = displayUnit.efficiencyValue(vehicle.cachedAverageEfficiency ?? 0, from: storageUnit)
        var records: [FuelingHistoryRecord] = []
        var recordIDs: Set<PersistentIdentifier> = []
        let query = FetchDescriptor<FuelingRecord>(
            predicate: #Predicate { $0.vehicleRelationship?.id == vehicleID },
            sortBy: [SortDescriptor(\.date), SortDescriptor(\.odometer), SortDescriptor(\.id)])
        try modelContext.enumerate(query, batchSize: 256) { record in
            try Task.checkCancellation()
            records.append(FuelingHistoryRecord(record: record, storageUnit: storageUnit))
            recordIDs.insert(record.persistentModelID)
        }
        let totals = VehicleHistoryTotals(
            spent: vehicle.cachedTotalSpent ?? 0, distance: vehicle.cachedTotalDistance ?? 0,
            fuel: vehicle.cachedTotalFuel ?? 0, averageEfficiency: vehicle.cachedAverageEfficiency ?? 0,
            averageFillUpCost: vehicle.cachedAverageFillUpCost ?? 0)
        return VehicleHistorySource(
            records: records, storageUnit: storageUnit, displayUnit: displayUnit,
            averageEfficiency: averageEfficiency, totals: totals,
            identifiers: VehicleHistoryIdentifiers(vehicle: vehicle.persistentModelID, records: recordIDs))
    }
}

/// Owns the immutable catalog and indexes off the UI actor. Search, sorting and
/// pagination reuse it without another store read or managed-model projection.
actor VehicleHistoryRepository {
    typealias Load = @Sendable () async throws -> VehicleHistorySource
    private let load: Load
    private var sourceRevision: UInt64?
    private var sourceSaveGeneration: UInt64?
    private var version = UUID()
    private var activeRead = UUID()
    private var source: VehicleHistorySource?
    private var index = HistoryRecordsIndex(chronologicalRecords: [], displayUnit: .imperial)
    private var latest: FuelingHistoryRecord?
    private var latestEfficiency = 0.0
    private var chartInput: ChartInput?
    private var presentation: VehicleHistoryPresentation?
    private var lastQuery: Query?
    private var matchingPositions: [Int] = []
    private(set) var sourceLoads = 0
    private(set) var chartPreparations = 0
    private(set) var queryEvaluations = 0

    struct Query: Equatable, Sendable {
        let searchText: String
        let sortOrder: HistorySortOrder
        let locale: Locale

        init(searchText: String, sortOrder: HistorySortOrder, locale: Locale = .current) {
            self.searchText = searchText
            self.sortOrder = sortOrder
            self.locale = locale
        }
    }

    init(load: @escaping Load) { self.load = load }

    init(container: ModelContainer, vehicleID: UUID) {
        load = {
            try await ModelStoreReader.read(container: container) { reader in
                try reader.readHistory(vehicleID: vehicleID)
            }
        }
    }

    func refresh(
        revision: UInt64, saveGeneration: UInt64 = 0, format: MetricEfficiencyFormat, calendar: Calendar = .current
    ) async throws -> VehicleHistoryPresentation
    {
        try Task.checkCancellation()
        if sourceRevision != revision || sourceSaveGeneration != saveGeneration {
            let attempt = UUID()
            activeRead = attempt
            let loaded = try await load()
            try Task.checkCancellation()
            guard activeRead == attempt else { throw CancellationError() }
            guard Set(loaded.records.lazy.map(\.id)).count == loaded.records.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var ordered = loaded.records
            if zip(ordered, ordered.dropFirst()).contains(where: { FuelingHistoryRecord.precedes($1, $0) }) {
                ordered.sort(by: FuelingHistoryRecord.precedes)
            }
            try Task.checkCancellation()
            sourceLoads += 1
            source = VehicleHistorySource(
                records: ordered, storageUnit: loaded.storageUnit, displayUnit: loaded.displayUnit,
                averageEfficiency: loaded.averageEfficiency, totals: loaded.totals, identifiers: loaded.identifiers)
            sourceRevision = revision
            sourceSaveGeneration = saveGeneration
            version = UUID()
            index = HistoryRecordsIndex(chronologicalRecords: ordered, displayUnit: loaded.displayUnit)
            latest = ordered.last
            latestEfficiency = latest?.cachedEfficiency ?? 0
            // Preserve the last-card fallback for legacy incomplete caches,
            // using the already ordered values rather than a relationship scan.
            if let latest, latest.cachedEfficiency == nil, !latest.hasIntervalCache,
                ordered.count > 1
            {
                let previous = ordered[ordered.count - 2]
                latestEfficiency =
                    FuelEfficiencyPolicy.rawEfficiency(
                        distanceDriven: latest.values.odometer - previous.values.odometer,
                        fuelAmount: latest.values.fuelAmount, currentFillUpType: latest.values.fillUpType,
                        previousFillUpType: previous.values.fillUpType, previousIsFirstRecord: ordered.count == 2) ?? 0
            }
            lastQuery = nil
            matchingPositions = []
        } else if let presentation, presentation.chartData.metricEfficiencyFormat == format,
            presentation.chartData.calendar == calendar
        {
            return presentation
        }
        guard let source else { throw FuelingRecordEditingError.recordUnavailable }
        let input = ChartInput(
            records: source.records.map { record in
                ChartRecordSnapshot(
                    id: record.id, date: record.values.date,
                    odometer: record.values.odometer,
                    cachedEfficiency: record.cachedEfficiency.map {
                        source.displayUnit.efficiencyValue($0, from: record.storageUnit)
                    }, fuelAmount: record.values.fuelAmount, totalCost: record.values.totalCost,
                    pricePerFuelUnit: source.displayUnit.priceValue(
                        record.values.pricePerFuelUnit, from: record.storageUnit))
            }, unitSystem: source.displayUnit, rawAverageEfficiency: source.averageEfficiency,
            metricEfficiencyFormat: format, calendar: calendar)
        let chartData: PrecomputedChartData
        if let presentation, input == chartInput {
            chartData = presentation.chartData
        } else {
            chartData = PrecomputedChartData(chronologicalInput: input)
            chartInput = input
            chartPreparations += 1
        }
        let refreshed = VehicleHistoryPresentation(
            version: version, storageUnit: source.storageUnit, displayUnit: source.displayUnit,
            totals: source.totals, recordCount: source.records.count, baselineRecordID: source.records.first?.id,
            latestRecord: latest,
            latestEfficiency: latestEfficiency, averageCostPerDistance: Self.averageCostPerDistance(source.records),
            chartData: chartData, identifiers: source.identifiers)
        presentation = refreshed
        return refreshed
    }

    /// Use the same measured intervals in both halves of the ratio. Reuse the
    /// ordered readings so this works with legacy or incomplete record caches.
    private static func averageCostPerDistance(_ ordered: [FuelingHistoryRecord]) -> Double {
        var cost = 0.0
        var distance = 0.0
        for (previous, current) in zip(ordered, ordered.dropFirst()) {
            let interval = current.values.odometer - previous.values.odometer
            guard previous.values.odometer > 0, interval > 0, interval.isFinite, current.values.totalCost.isFinite
            else { continue }
            cost += current.values.totalCost
            distance += interval
        }
        let average = distance > 0 ? cost / distance : 0
        return average.isFinite ? average : 0
    }

    /// Every record matching the query, in display order. The list is lazy, so
    /// the view receives the whole result instead of paging through it.
    func records(version: UUID, query: Query) throws -> [FuelingHistoryRecord]? {
        try Task.checkCancellation()
        guard version == self.version, let source else { return nil }
        if query != lastQuery {
            matchingPositions = index.positions(
                searchText: query.searchText, sortOrder: query.sortOrder, locale: query.locale)
            lastQuery = query
            queryEvaluations += 1
        }
        return matchingPositions.map { source.records[$0] }
    }
}

/// A small UI-facing state owner. Its task identity contains only a source
/// revision and presentation settings, never a projection of the history.
/// Creating one does no work: views may construct it on every redraw, and it
/// starts observing saves with its first reload.
@MainActor
@Observable
final class VehicleHistoryModel {
    private(set) var revision: UInt64 = 0
    private(set) var presentation: VehicleHistoryPresentation?
    private(set) var failed = false
    private let container: ModelContainer
    private let repository: VehicleHistoryRepository
    @ObservationIgnored private var saveObserver: AnyCancellable?
    @ObservationIgnored private var reloadAttempt = UUID()
    @ObservationIgnored private var retryEpoch: UInt64 = 0
    private struct SaveState {
        var generation: UInt64 = 0
        var identifiers: VehicleHistoryIdentifiers?
    }
    private let saveState = OSAllocatedUnfairLock(initialState: SaveState())
    @ObservationIgnored private var presentationGeneration: UInt64?
    private static let logger = Logger(subsystem: "me.tianshilei.fuelio", category: "VehicleHistory")

    init(container: ModelContainer, vehicleID: UUID, repository: VehicleHistoryRepository? = nil) {
        self.container = container
        self.repository = repository ?? VehicleHistoryRepository(container: container, vehicleID: vehicleID)
    }

    /// Subscribes before the first read begins, so saves during that read
    /// still invalidate it.
    private func observeSavesIfNeeded() {
        guard saveObserver == nil else { return }
        let state = saveState
        saveObserver = ModelStoreChange.publisher(in: container, affecting: ["Vehicle", "FuelingRecord"]) {
            details in
            let history = state.withLock { $0.identifiers }
            return Self.affectsHistory(details, history: history)
        }
            .map { _ in
                state.withLock {
                    $0.generation &+= 1
                    $0.identifiers = nil
                }
            }
            .receive(on: RunLoop.main)
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.revision &+= 1 }
    }

    private nonisolated static func affectsHistory(
        _ details: ModelStoreChange.Details, history: VehicleHistoryIdentifiers?
    ) -> Bool {
        guard let history else { return true }
        switch details {
        case .committed(let changed):
            // Owners were read before the commit, so this covers inserted and
            // deleted records; membership covers records moved away.
            return changed.contains(history.vehicle) || !history.records.isDisjoint(with: changed)
        case .saved(let context, let key, let changed):
            return affectsHistory(changed, key: key, in: context, history: history)
        }
    }

    private nonisolated static func affectsHistory(
        _ changed: [PersistentIdentifier], key: ModelContext.NotificationKey,
        in context: ModelContext, history: VehicleHistoryIdentifiers
    ) -> Bool {
        guard let storeID = history.vehicle.storeIdentifier, changed.allSatisfy({ $0.storeIdentifier == storeID })
        else { return true }
        // Membership also identifies records deleted or moved away from this vehicle.
        if changed.contains(history.vehicle) || !history.records.isDisjoint(with: changed) { return true }
        if key == .deletedIdentifiers { return false }
        let records = changed.filter { $0.entityName == "FuelingRecord" }
        guard !records.isEmpty else { return false }
        // Saved models can already be unregistered. Check current ownership
        // with a scoped read on the notification's posting executor.
        let ownerID = history.vehicle
        var query = FetchDescriptor<FuelingRecord>(predicate: #Predicate {
            records.contains($0.persistentModelID) && $0.vehicleRelationship?.persistentModelID == ownerID
        })
        query.fetchLimit = 1
        guard let count = try? context.fetchCount(query) else { return true }
        return count > 0
    }

    func retry() {
        retryEpoch &+= 1
        revision &+= 1
    }

    func reload(revision: UInt64, format: MetricEfficiencyFormat) async {
        observeSavesIfNeeded()
        let attempt = UUID()
        reloadAttempt = attempt
        let generation = saveState.withLock { $0.generation }
        do {
            let result = try await repository.refresh(revision: retryEpoch, saveGeneration: generation, format: format)
            guard !Task.isCancelled, self.revision == revision, reloadAttempt == attempt,
                saveState.withLock({ state in
                    guard state.generation == generation else { return false }
                    state.identifiers = result.identifiers
                    return true
                })
            else { return }
            presentationGeneration = generation
            if presentation?.version != result.version || presentation?.chartData.metricEfficiencyFormat != format
                || presentation?.chartData.calendar != result.chartData.calendar
            {
                presentation = result
            }
            if failed { failed = false }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, self.revision == revision, reloadAttempt == attempt,
                saveState.withLock({ $0.generation }) == generation
            else { return }
            Self.logger.error("Failed to read vehicle history: \(error)")
            failed = true
        }
    }

    func records(version: UUID, query: VehicleHistoryRepository.Query) async -> [FuelingHistoryRecord]? {
        guard presentation?.version == version, presentationGeneration == saveState.withLock({ $0.generation }) else {
            return nil
        }
        let records = try? await repository.records(version: version, query: query)
        guard !Task.isCancelled, presentation?.version == version,
            presentationGeneration == saveState.withLock({ $0.generation })
        else { return nil }
        return records
    }
}
