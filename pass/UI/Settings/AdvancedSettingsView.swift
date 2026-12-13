import AuthenticationServices
import passKit
import SwiftUI

@MainActor
struct AdvancedSettingsView: View {
    @State private var encryptInArmored = Defaults.encryptInArmored
    @State private var signatureText = ""
    @Environment(\.dismiss) private var dismiss

    private let store = PasswordStore.shared

    var body: some View {
        Form {
            Section {
                Toggle("EncryptInAsciiArmored".localize(), isOn: $encryptInArmored)
                    .onChange(of: encryptInArmored) { _, newValue in
                        Defaults.encryptInArmored = newValue
                    }
            }

            Section {
                NavigationLink(value: SettingsRoute.gitConfig) {
                    LabeledContent("GitSignature".localize(), value: signatureText)
                }
                Button("ClearSuggestions".localize()) {
                    clearSuggestions()
                }
            }

            Section("PasswordStoreData".localize()) {
                Button("DiscardAllLocalChanges".localize(), role: .destructive) {
                    Task { await discardChanges() }
                }
                Button("ErasePasswordStoreData".localize(), role: .destructive) {
                    Task { await eraseData() }
                }
            }
        }
        .navigationTitle("Advanced".localize())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { signatureText = Self.makeSignatureText(store: store) }
    }

    private static func makeSignatureText(store: PasswordStore) -> String {
        if Defaults.gitSignatureName == nil, Defaults.gitSignatureEmail == nil {
            return "NotSet".localize()
        }
        let signature = store.gitSignatureForNow
        return "\(signature?.name ?? "") <\(signature?.email ?? "")>"
    }

    private func eraseData() async {
        let answer = await PromptCenter.shared.present(
            .confirm(
                title: "ErasePasswordStoreData?".localize(),
                message: "EraseExplanation.".localize(),
                confirmTitle: "ErasePasswordStoreData".localize(),
                destructive: true
            )
        )
        guard answer == .confirmed else {
            return
        }
        let toasts = ToastCenter.shared
        toasts.show("Erasing...".localize())
        store.erase()
        dismiss()
        toasts.success("Done".localize())
    }

    private func discardChanges() async {
        let answer = await PromptCenter.shared.present(
            .confirm(
                title: "DiscardAllLocalChanges?".localize(),
                message: "DiscardExplanation.".localize(),
                confirmTitle: "DiscardAllLocalChanges".localize(),
                destructive: true
            )
        )
        guard answer == .confirmed else {
            return
        }
        let toasts = ToastCenter.shared
        toasts.show("Resetting...".localize())
        do {
            let numberDiscarded = try store.reset()
            dismiss()
            toasts.success("DiscardedCommits(%d)".localize(numberDiscarded))
        } catch {
            toasts.dismiss()
            await PromptCenter.shared.present(.error(error.localizedDescription))
        }
    }

    private func clearSuggestions() {
        ASCredentialIdentityStore.shared.removeAllCredentialIdentities { _, error in
            Task { @MainActor in
                if let error {
                    ToastCenter.shared.error("FailedToClearQuickTypeSuggestions".localize(error))
                } else {
                    ToastCenter.shared.success("Done".localize())
                }
            }
        }
    }
}
