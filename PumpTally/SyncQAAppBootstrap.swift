import CloudKit
import Foundation
import SwiftData

/// Only the SyncQA configuration compiles this composition root. The full app
/// uses the native transport with an explicit, isolated Development container.
@MainActor
enum AppBootstrap {
    static func makeEnvironment() throws -> ApplicationEnvironment {
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema,
            migrationPlan: PumpTallyMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, cloudKitDatabase: .none)]
        )
        let writer = OwnedModelStore(container: container)
        let native = NativeCloudSyncEnvironment(container: CKContainer(identifier: testContainerIdentifier))
        let syncService = CloudSyncService(writer: writer, environment: native)
        return ApplicationEnvironment(
            writer: writer, cloudSyncService: syncService,
            lifecycle: ApplicationLifecycleCoordinator(writer: writer, syncService: syncService))
    }

    /// `<prefix>.fuelio.SyncQA` shares the probe's `iCloud.<prefix>.fuelio.CloudKitProbe`,
    /// as Config/ApplicationSyncQA.xcconfig signs it. It is never the published container.
    private static var testContainerIdentifier: String {
        let suffix = ".SyncQA"
        guard let bundleID = Bundle.main.bundleIdentifier, bundleID.hasSuffix(suffix) else {
            preconditionFailure("Sync QA requires its own bundle identifier")
        }
        return "iCloud.\(bundleID.dropLast(suffix.count)).CloudKitProbe"
    }
}
