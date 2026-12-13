import passKit
import UIKit

@MainActor
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    private var passcodeLockPresenter: PasscodeLockPresenter?
    private weak var presenterWindow: UIWindow?
    private var didPresentInitialLock = false

    func scene(_: UIScene, willConnectTo _: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let shortcutItem = connectionOptions.shortcutItem {
            _ = handle(shortcutItem)
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        if let windowScene = scene as? UIWindowScene {
            presentPasscodeLock(in: windowScene)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // SwiftUI may not have created the window yet when the scene first enters the foreground.
        if !didPresentInitialLock, let windowScene = scene as? UIWindowScene {
            presentPasscodeLock(in: windowScene)
        }
    }

    func windowScene(_: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(handle(shortcutItem))
    }

    private func presentPasscodeLock(in scene: UIWindowScene) {
        guard let window = scene.windows.first(where: { $0.windowLevel == .normal }) ?? scene.windows.first else {
            return
        }
        // PasscodeLockPresenter keeps its lock window alive, so reuse it unless the main window was replaced.
        if passcodeLockPresenter == nil || presenterWindow !== window {
            passcodeLockPresenter?.dismiss()
            passcodeLockPresenter = PasscodeLockPresenter(mainWindow: window)
            presenterWindow = window
        }
        passcodeLockPresenter?.present(windowLevel: scene.windows.last?.windowLevel.rawValue)
        didPresentInitialLock = true
    }

    private func handle(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard shortcutItem.type == Globals.bundleIdentifier + ".search" else {
            return false
        }
        PassModel.shared.selectedTab = .passwords
        popLegacyPasswordsToRoot()
        // Give the list time to appear (cold launch) before asking it to focus the search field.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: .passwordSearch, object: nil)
        }
        return true
    }

    private func popLegacyPasswordsToRoot() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let tabBarController = windows.lazy.compactMap({ Self.findTabBarController(in: $0.rootViewController) }).first else {
            return
        }
        tabBarController.selectedIndex = 0
        (tabBarController.selectedViewController as? UINavigationController)?.popToRootViewController(animated: false)
    }

    private static func findTabBarController(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else {
            return nil
        }
        if let tabBarController = controller as? UITabBarController {
            return tabBarController
        }
        for child in controller.children {
            if let found = findTabBarController(in: child) {
                return found
            }
        }
        return findTabBarController(in: controller.presentedViewController)
    }
}
