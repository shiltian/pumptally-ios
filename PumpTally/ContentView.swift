import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import os

struct ContentView: View {
    @Environment(OwnedModelStore.self) private var writer
    @Environment(CloudSyncService.self) private var cloudSyncService
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Vehicle.createdAt, order: .reverse) private var vehicles: [Vehicle]

    // Binding from PumpTallyApp for incoming file URLs
    @Binding var importedFile: CSVImportFile?

    @State private var showingAddVehicle = false
    @State private var createdVehicleID: UUID?
    @State private var navigationPath: [UUID] = []
    @State private var hasPerformedInitialNavigation = false
    private let fuelingShortcut = FuelingShortcutRequest.shared

    private struct VehicleSheet: Identifiable {
        enum Content {
            case addFueling
            case summary(FuelingSummaryData)
            case settings
        }

        let id = UUID()
        let vehicleID: UUID
        let content: Content
    }

    @State private var vehicleSheet: VehicleSheet?
    @State private var pendingSummary: VehicleSheet?

    private var vehicleIDs: [UUID] { vehicles.map(\.id) }

    // CSV Import state
    @State private var importedRecordsCount = 0
    @State private var pendingImportedCount: Int?
    @State private var showingImportSuccess = false

    // Store the last viewed vehicle ID
    @AppStorage("lastViewedVehicleID") private var lastViewedVehicleID: String = ""

    private var canOpenFuelingShortcut: Bool {
        fuelingShortcut.isPending && scenePhase == .active && !showingAddVehicle
            && importedFile == nil && !showingImportSuccess
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if vehicles.isEmpty {
                    EmptyVehicleView(showingAddVehicle: $showingAddVehicle)
                } else {
                    VehicleListView(
                        vehicles: vehicles,
                        showingAddVehicle: $showingAddVehicle
                    )
                }
            }
            .navigationDestination(for: UUID.self) { vehicleID in
                if let vehicle = vehicles.first(where: { $0.id == vehicleID }) {
                    VehicleDetailView(vehicle: vehicle, container: writer.container) {
                        presentVehicleSheet(.addFueling, for: vehicleID)
                    } onOpenSettings: {
                        presentVehicleSheet(.settings, for: vehicleID)
                    }
                    .onAppear {
                        if lastViewedVehicleID != vehicleID.uuidString {
                            lastViewedVehicleID = vehicleID.uuidString
                        }
                    }
                }
            }
            .onChange(of: vehicleIDs, initial: true) { _, currentIDs in
                reconcileNavigation(with: currentIDs)
            }
            .onChange(of: canOpenFuelingShortcut, initial: true) { _, canOpen in
                if canOpen { openFuelingFromShortcut() }
            }
            .sheet(
                isPresented: $showingAddVehicle,
                onDismiss: {
                    if let id = createdVehicleID { navigationPath = [id] }
                    createdVehicleID = nil
                }
            ) {
                AddVehicleView { createdVehicleID = $0 }
            }
            .sheet(
                item: $importedFile,
                onDismiss: {
                    if let count = pendingImportedCount {
                        importedRecordsCount = count
                        pendingImportedCount = nil
                        showingImportSuccess = true
                    }
                }
            ) { file in
                CSVImportView(fileURL: file.url, vehicles: vehicles, onImport: handleCSVImport)
            }
        }
        // A shortcut can arrive while a destination such as History search is visible.
        .sheet(item: $vehicleSheet, onDismiss: vehicleSheetDidDismiss) { sheet in
            if let vehicle = vehicles.first(where: { $0.id == sheet.vehicleID }) {
                switch sheet.content {
                case .addFueling:
                    FuelingRecordEditorView(vehicle: vehicle) { record in
                        guard vehicleSheet?.id == sheet.id else { return }
                        let summary = FuelingSummaryData(
                            record: record,
                            vehicleName: vehicle.displayName,
                            unitSystem: vehicle.displayUnitSystem,
                            metricEfficiencyFormat: .stored(for: vehicle.id))
                        pendingSummary = VehicleSheet(vehicleID: sheet.vehicleID, content: .summary(summary))
                    }
                case .summary(let summary):
                    FuelingSummaryPopup(data: summary)
                case .settings:
                    VehicleSettingsView(vehicle: vehicle)
                }
            }
        }
        .alert("Import Successful", isPresented: $showingImportSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(importedRecordsCount) records imported successfully")
        }
    }

    private func handleCSVImport(count: Int) {
        pendingImportedCount = count
    }

    private func openFuelingFromShortcut() {
        guard canOpenFuelingShortcut else { return }
        // Keep settings and the saved summary visible until they are dismissed.
        switch vehicleSheet?.content {
        case .settings, .summary: return
        case .addFueling, nil: break
        }
        guard fuelingShortcut.consume(), vehicleSheet == nil,
            let vehicleID = preferredVehicleID(in: vehicleIDs)
        else { return }
        presentVehicleSheet(.addFueling, for: vehicleID)
    }

    private func presentVehicleSheet(_ content: VehicleSheet.Content, for vehicleID: UUID) {
        pendingSummary = nil
        vehicleSheet = VehicleSheet(vehicleID: vehicleID, content: content)
    }

    private func vehicleSheetDidDismiss() {
        let summary = pendingSummary
        pendingSummary = nil
        if vehicleSheet == nil, let summary, vehicleIDs.contains(summary.vehicleID) {
            vehicleSheet = summary
        }
        openFuelingFromShortcut()
    }

    private func preferredVehicleID(in currentIDs: [UUID]) -> UUID? {
        if let rememberedID = UUID(uuidString: lastViewedVehicleID), currentIDs.contains(rememberedID) {
            return rememberedID
        }
        return currentIDs.first
    }

    /// Navigation follows stable IDs rather than the lifetime of SwiftData
    /// instances. A refresh can replace an object without replacing its route.
    private func reconcileNavigation(with currentIDs: [UUID]) {
        let availableIDs = Set(currentIDs)
        if let vehicleSheet, !availableIDs.contains(vehicleSheet.vehicleID) {
            self.vehicleSheet = nil
            pendingSummary = nil
        }
        let updatedPath: [UUID]
        if hasPerformedInitialNavigation {
            updatedPath = navigationPath.filter { availableIDs.contains($0) }
        } else {
            hasPerformedInitialNavigation = true
            updatedPath = preferredVehicleID(in: currentIDs).map { [$0] } ?? []
        }
        if navigationPath != updatedPath { navigationPath = updatedPath }
    }
}

struct EmptyVehicleView: View {
    @Binding var showingAddVehicle: Bool
    @State private var showingSettings = false

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "car.fill")
                .font(.system(size: 80))
                .foregroundStyle(LinearGradient.brandDiagonal)

            Text("Welcome to PumpTally")
                .font(.appDisplay)
                .fontWeight(.bold)

            Text("Track your fuel consumption, costs, and efficiency.")
                .font(.appBody)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Button(action: { showingAddVehicle = true }) {
                Label("Add Your First Vehicle", systemImage: "plus.circle.fill")
                    .font(.appButton)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 16)
                    .background(LinearGradient.brandHorizontal)
                    .clipShape(Capsule())
            }
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient.subtleBackground)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: { showingSettings = true }) {
                    Image(systemName: "gearshape")
                }
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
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
    return ContentView(importedFile: .constant(nil))
        .modelContainer(container)
        .environment(CloudSyncService(writer: writer))
        .environment(writer)
}
