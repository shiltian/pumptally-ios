import Combine
import Foundation
import Observation
import SwiftData

/// One sequential consumer owns write ordering across native SwiftData actors.
/// Each request gets a fresh context, including after failure. Accepted requests
/// finish atomically; cancellation is checked before accepting another request.
@MainActor
@Observable
final class OwnedModelStore {
    typealias Commit = @Sendable (isolated ModelStoreActor) throws -> Void
    private typealias Operation = @Sendable () async -> Void
    private let submissions: AsyncStream<Operation>.Continuation
    private let worker: Task<Void, Never>
    let container: ModelContainer
    private let commit: Commit

    init(container: ModelContainer, commit: @escaping Commit = { try $0.modelContext.save() }) {
        self.container = container
        self.commit = commit
        let (operations, submissions) = AsyncStream<Operation>.makeStream()
        self.submissions = submissions
        worker = Task.detached(priority: .utility) {
            for await execute in operations { await execute() }
        }
    }

    deinit { submissions.finish() }

    func transaction<Result: Sendable>(
        commit override: Commit? = nil,
        _ stage: @escaping @Sendable (isolated ModelStoreActor) throws -> Result
    ) async throws -> Result {
        try Task.checkCancellation()
        let container = container
        let commit = override ?? commit
        return try await enqueue {
            let actor = await ModelStoreActor.make(container: container)
            return try await actor.transaction(commit: commit, stage)
        }
    }

    /// Shutdown drains accepted writes even when its caller was cancelled.
    func drain() async {
        do { _ = try await enqueue { () } } catch { await worker.value }
    }

    private func enqueue<Result: Sendable>(
        _ request: @escaping @Sendable () async throws -> Result
    ) async throws -> Result {
        try await withCheckedThrowingContinuation { response in
            let operation: Operation = {
                do { response.resume(returning: try await request()) } catch { response.resume(throwing: error) }
            }
            switch submissions.yield(operation) {
            case .enqueued: break
            case .dropped, .terminated: response.resume(throwing: CancellationError())
            @unknown default: response.resume(throwing: CancellationError())
            }
        }
    }
}

/// Context and model access stay on SwiftData's own serial executor. Only this
/// file constructs these actors; consumers submit typed persistence commands.
@ModelActor
actor ModelStoreActor {
    static func make(container: ModelContainer) async -> ModelStoreActor {
        if #available(iOS 18, *) {
            return await Task.detached(priority: .utility) { ModelStoreActor(modelContainer: container) }.value
        }
        // iOS 17 doesn't refresh @Query values after a private-queue save.
        // Constructing here selects SwiftData's native main-queue executor;
        // each command still owns a fresh context and the same serial boundary.
        return await MainActor.run { ModelStoreActor(modelContainer: container) }
    }

    func transaction<Result: Sendable>(
        commit: OwnedModelStore.Commit,
        _ stage: @Sendable (isolated ModelStoreActor) throws -> Result
    ) throws -> Result {
        modelContext.autosaveEnabled = false
        do {
            let result = try stage(self)
            if modelContext.hasChanges {
                var entities: Set<String> = []
                if #unavailable(iOS 18) {
                    let models =
                        modelContext.insertedModelsArray + modelContext.changedModelsArray
                        + modelContext.deletedModelsArray
                    entities = Set(models.map { String(describing: type(of: $0)) })
                }
                try commit(self)
                if #unavailable(iOS 18) {
                    // iOS 17 doesn't emit the public ModelContext save notification
                    // for these commits. Send only value metadata after success.
                    NotificationCenter.default.post(
                        name: ModelStoreChange.didCommit, object: modelContainer, userInfo: ["entities": entities])
                }
            }
            return result
        } catch {
            // Newer SwiftData requires a clean context when releasing its actor.
            // iOS 17 can trap while rolling back a failed deletion; discard that
            // command's fresh context with autosaving disabled instead.
            if #available(iOS 18, *) { modelContext.rollback() }
            throw error
        }
    }
}

enum ModelStoreChange {
    static let didCommit = Notification.Name("PumpTally.ModelStore.didCommit")

    static func publisher(
        in container: ModelContainer, affecting entities: Set<String>,
        matching: @escaping @Sendable (ModelContext, ModelContext.NotificationKey, [PersistentIdentifier]) -> Bool = {
            _, _, _ in true
        }
    ) -> AnyPublisher<Void, Never> {
        NotificationCenter.default.publisher(for: ModelContext.didSave)
            .merge(with: NotificationCenter.default.publisher(for: didCommit, object: container))
            .filter { affects(entities, in: $0, container: container, matching: matching) }
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    private static func entities(in notification: Notification, container: ModelContainer) -> Set<String>? {
        guard notification.name == didCommit, let source = notification.object as? ModelContainer,
            source === container
        else { return nil }
        return notification.userInfo?["entities"] as? Set<String>
    }

    /// Inspect a native notification on the posting executor. Subscribers can
    /// forward the resulting value signal without moving a managed context.
    private static func affects(
        _ entities: Set<String>, in notification: Notification, container: ModelContainer,
        matching: (ModelContext, ModelContext.NotificationKey, [PersistentIdentifier]) -> Bool
    ) -> Bool {
        if let changed = Self.entities(in: notification, container: container) {
            return !changed.isDisjoint(with: entities)
        }
        guard let context = notification.object as? ModelContext, context.container === container else { return false }
        let invalidationKey = ModelContext.NotificationKey.invalidatedAllIdentifiers
        if let value = notification.userInfo?[invalidationKey.rawValue] ?? notification.userInfo?[invalidationKey] {
            if let all = value as? Bool {
                if all { return true }
            } else if let ids = value as? [PersistentIdentifier] {
                if !ids.isEmpty { return true }
            } else {
                return true
            }
        }
        var recognized = false
        for key in [ModelContext.NotificationKey.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers] {
            guard let value = notification.userInfo?[key.rawValue] ?? notification.userInfo?[key] else { continue }
            let ids: [PersistentIdentifier]
            if let array = value as? [PersistentIdentifier] {
                ids = array
            } else if let set = value as? Set<PersistentIdentifier> {
                ids = Array(set)
            } else {
                return true
            }
            recognized = true
            let relevant = ids.filter { entities.contains($0.entityName) }
            if !relevant.isEmpty && matching(context, key, relevant) { return true }
        }
        // Refresh conservatively when native notifications omit model details.
        return !recognized
    }
}
