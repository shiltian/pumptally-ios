import SwiftUI
import UIKit

@main
struct PumpTallyApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: PumpTallyAppDelegate
    @State private var loader = ApplicationEnvironmentLoader {
        try AppBootstrap.makeEnvironment()
    }

    var body: some Scene {
        WindowGroup {
            ApplicationRootView(loader: loader)
        }
    }
}

private final class PumpTallyAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication {
            configuration.delegateClass = HomeScreenQuickActionDelegate.self
        }
        return configuration
    }
}

private final class HomeScreenQuickActionDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem {
            _ = handle(item)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(handle(item))
    }

    private func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type == "me.tianshilei.fuelio.addFueling" else { return false }
        FuelingShortcutRequest.shared.request()
        return true
    }
}
