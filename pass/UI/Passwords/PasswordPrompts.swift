import passKit
import SwiftUI

extension PromptCenter {
    /// Shows a decrypt/encrypt failure. A cancelled operation (for example a dismissed PIN prompt) shows nothing.
    @discardableResult
    func presentFailure(_ error: Error, title: String) async -> PromptResult {
        switch error {
        case ModelError.cancelled:
            return .cancelled
        case let ModelError.missingKey(appError):
            return await present(.missingKey(title: title, message: appError.localizedDescription))
        default:
            return await present(.error(error.localizedDescription, title: title))
        }
    }
}

struct KeyChoiceRequest: Identifiable {
    let id = UUID()
    let keyIDs: [String]
    let onPick: (String) -> Void
    let onCancel: () -> Void

    /// Lists the imported keys like the old "Select Key" action sheet. Without keys the user is sent to Settings.
    @MainActor
    static func make(onPick: @escaping (String) -> Void, onCancel: @escaping () -> Void) -> KeyChoiceRequest? {
        let keyIDs = (try? PGPAgent.shared.getShortKeyID()) ?? []
        guard !keyIDs.isEmpty else {
            SettingsModel.shared.open(.pgpKey)
            PassModel.shared.selectedTab = .settings
            onCancel()
            return nil
        }
        return KeyChoiceRequest(keyIDs: keyIDs, onPick: onPick, onCancel: onCancel)
    }
}

private struct KeyChoiceDialog: ViewModifier {
    @Binding var request: KeyChoiceRequest?

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Select from imported keys",
            isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
            titleVisibility: .visible,
            presenting: request
        ) { request in
            ForEach(request.keyIDs, id: \.self) { keyID in
                Button(keyID) { request.onPick(keyID) }
            }
            Button("Cancel".localize(), role: .cancel) { request.onCancel() }
        }
    }
}

extension View {
    func keyChoiceDialog(_ request: Binding<KeyChoiceRequest?>) -> some View {
        modifier(KeyChoiceDialog(request: request))
    }
}
