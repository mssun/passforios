import SwiftUI

/// Hosts the storyboard's tab bar controller until its tabs are replaced by SwiftUI screens.
struct LegacyRootView: UIViewControllerRepresentable {
    func makeUIViewController(context _: Context) -> UIViewController {
        UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()!
    }

    func updateUIViewController(_: UIViewController, context _: Context) {}
}

/// The storyboard's Settings split view controller, lifted out of its tab bar controller.
struct LegacySettingsTab: UIViewControllerRepresentable {
    func makeUIViewController(context _: Context) -> UIViewController {
        let tabBarController = UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController() as! UITabBarController
        let settings = tabBarController.viewControllers![1]
        tabBarController.viewControllers = []
        return settings
    }

    func updateUIViewController(_: UIViewController, context _: Context) {}
}
