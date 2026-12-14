import SwiftUI
import SwiftData

struct FuelingRecordEditSelection: Identifiable, Sendable {
    let id: UUID
    let values: FuelingRecordValues
    let storageUnit: UnitSystem

    @MainActor
    init(record: FuelingRecord) {
        id = record.id
        values = FuelingRecordValues(record: record)
        storageUnit = record.vehicle.unitSystem
    }

    init(record: FuelingHistoryRecord) {
        id = record.id
        values = record.values
        storageUnit = record.storageUnit
    }
}

struct EditRecordView: View {
    let selection: FuelingRecordEditSelection
    let vehicle: Vehicle
    let history: FuelingRecordEditorHistory

    @State private var isSaving = false
    @Environment(OwnedModelStore.self) private var writer
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FuelingRecordDraft
    @State private var saveError: String?

    init(selection: FuelingRecordEditSelection, vehicle: Vehicle, history: FuelingRecordEditorHistory) {
        self.selection = selection
        self.history = history
        self.vehicle = vehicle
        _draft = State(
            initialValue: FuelingRecordDraft(
                values: selection.values, storageUnit: selection.storageUnit,
                inputUnit: vehicle.displayUnitSystem))
    }

    private var chronologyValidation: OdometerChronologyValidation? {
        history.validate(
            date: draft.date,
            odometer: draft.storageOdometer ?? 0,
            original: OdometerReadingSnapshot(
                id: selection.id, date: selection.values.date, odometer: selection.values.odometer)
        )
    }

    private func isValid(_ validation: OdometerChronologyValidation?) -> Bool {
        guard validation?.isValid == true else { return false }
        return draft.isValid
    }

    var body: some View {
        let validation = chronologyValidation
        let canSave = isValid(validation)
        let save: () -> Void = { Task { await saveChanges() } }
        FuelingRecordEditorNavigation(
            title: "Edit Record", isSaving: isSaving, canSave: canSave, hasChanges: draft.hasUserChanges,
            saveError: $saveError, save: save
        ) {
            FuelingRecordFormView(
                vehicleName: vehicle.displayName, metricEfficiencyFormat: .defaultFormat, draft: $draft,
                validation: validation, preview: nil, canSave: canSave, save: save)
        }
    }

    private func saveChanges() async {
        guard !isSaving else { return }
        hideKeyboard()
        isSaving = true
        defer { isSaving = false }
        guard isValid(chronologyValidation) else { return }
        do {
            try await FuelingRecordPersistenceService(writer: writer).update(
                recordID: selection.id, update: draft.makeUpdate()
            )
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

#Preview {
    let schema = Schema(versionedSchema: SchemaV6.self)
    let container = try! ModelContainer(
        for: schema,
        configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
    let writer = OwnedModelStore(container: container)
    let vehicle = Vehicle(name: "Test Car")
    let record = FuelingRecord(
        odometer: 1000,
        pricePerFuelUnit: 3.459,
        fuelAmount: 12.5,
        totalCost: 43.24,
        vehicle: vehicle
    )

    return EditRecordView(
        selection: FuelingRecordEditSelection(record: record), vehicle: vehicle,
        history: FuelingRecordEditorHistory(records: [record])
    )
        .modelContainer(container)
        .environment(writer)
}
