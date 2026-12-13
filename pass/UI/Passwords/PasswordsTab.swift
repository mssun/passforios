import passKit
import SwiftUI

private struct OpenPasswordKey: EnvironmentKey {
    static let defaultValue: ((PasswordTableEntry) -> Void)? = nil
}

extension EnvironmentValues {
    /// Set by the split layout so that opening a password fills the detail column instead of pushing onto the list's stack.
    var openPassword: ((PasswordTableEntry) -> Void)? {
        get { self[OpenPasswordKey.self] }
        set { self[OpenPasswordKey.self] = newValue }
    }
}

/// The password browser: a navigation stack on compact widths, a split view on regular widths.
@MainActor
struct PasswordsTab: View {
    var focusSearch = false

    @State private var path: [PasswordTableEntry] = []
    @State private var detailPath: [PasswordTableEntry] = []
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let model = PassModel.shared

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitView
            } else {
                NavigationStack(path: $path) {
                    PasswordListView(path: $path, focusSearchOnAppear: focusSearch)
                }
            }
        }
        .onChange(of: model.searchRequestToken) {
            path.removeAll()
            detailPath.removeAll()
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            NavigationStack(path: $path) {
                PasswordListView(path: $path, focusSearchOnAppear: focusSearch)
            }
        } detail: {
            NavigationStack(path: $detailPath) {
                ContentUnavailableView("PasswordStore".localize(), systemImage: "lock.rectangle.stack")
                    .navigationDestination(for: PasswordTableEntry.self) { entry in
                        PasswordDetailView(entry: entry)
                    }
            }
        }
        .environment(\.openPassword) { entry in
            detailPath = [entry]
        }
    }
}
