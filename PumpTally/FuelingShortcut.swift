import AppIntents
import Observation

struct AddFuelingIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Fueling"
    static let openAppWhenRun = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        FuelingShortcutRequest.shared.request()
        return .result()
    }
}

struct PumpTallyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddFuelingIntent(),
            phrases: ["Log fuel in \(.applicationName)"],
            shortTitle: "Add Fueling",
            systemImageName: "fuelpump.fill"
        )
    }
}

/// Retains an intent received before startup has made the garage available.
@MainActor
@Observable
final class FuelingShortcutRequest {
    static let shared = FuelingShortcutRequest()

    private(set) var isPending = false

    func request() {
        isPending = true
    }

    func consume() -> Bool {
        guard isPending else { return false }
        isPending = false
        return true
    }
}
