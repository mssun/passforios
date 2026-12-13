import SwiftUI

/// Hosts the storyboard's tab bar controller until its tabs are replaced by SwiftUI screens.
struct LegacyRootView: UIViewControllerRepresentable {
    func makeUIViewController(context _: Context) -> UIViewController {
        UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()!
    }

    func updateUIViewController(_: UIViewController, context _: Context) {}
}
