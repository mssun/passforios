import passKit
import SwiftUI

@main
struct PassApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            PassRootView()
        }
    }
}

private struct PassRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    // The first scene phases are inactive/background during launch and must not flash the cover.
    @State private var hasBeenActive = false

    var body: some View {
        LegacyRootView()
            .ignoresSafeArea()
            .toastHost()
            .promptHost()
            .overlay {
                if hasBeenActive, scenePhase != .active {
                    PrivacyCover()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    hasBeenActive = true
                case .inactive:
                    PersistenceController.shared.save()
                default:
                    break
                }
            }
    }
}
