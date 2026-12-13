import SwiftUI

@MainActor
struct RootView: View {
    @Bindable private var model = PassModel.shared

    var body: some View {
        if #available(iOS 26, *) {
            searchTabs
        } else if #available(iOS 18, *) {
            tabs
        } else {
            legacyTabs
        }
    }

    // iOS 26 gets the dedicated search tab, so the quick action focuses that one.
    @available(iOS 26, *)
    private var searchTabs: some View {
        TabView(selection: $model.selectedTab) {
            Tab("Passwords".localize(), systemImage: "lock", value: AppTab.passwords) {
                PasswordsTab()
            }
            Tab("Settings".localize(), systemImage: "gearshape", value: AppTab.settings) {
                settings
            }
            Tab("Search".localize(), systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                PasswordsTab(focusSearch: true)
            }
        }
        .onChange(of: model.searchRequestToken) {
            model.selectedTab = .search
        }
    }

    @available(iOS 18, *)
    private var tabs: some View {
        TabView(selection: $model.selectedTab) {
            Tab("Passwords".localize(), systemImage: "lock", value: AppTab.passwords) {
                PasswordsTab()
            }
            Tab("Settings".localize(), systemImage: "gearshape", value: AppTab.settings) {
                settings
            }
        }
    }

    private var legacyTabs: some View {
        TabView(selection: $model.selectedTab) {
            PasswordsTab()
                .tabItem { Label("Passwords".localize(), systemImage: "lock") }
                .tag(AppTab.passwords)
            settings
                .tabItem { Label("Settings".localize(), systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
    }

    private var settings: some View {
        SettingsView(qrScanner: Self.keyQRScanner)
    }

    private static let keyQRScanner: KeyQRScannerBuilder = { check, didFinish, onCancel in
        AnyView(QRScannerView(validate: check, onScan: { _ in didFinish() }, onCancel: onCancel))
    }
}
