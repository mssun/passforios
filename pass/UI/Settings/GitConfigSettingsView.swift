import ObjectiveGit
import passKit
import SwiftUI

@MainActor
struct GitConfigSettingsView: View {
    @State private var name = Defaults.gitSignatureName ?? ""
    @State private var email = Defaults.gitSignatureEmail ?? ""
    @Environment(\.dismiss) private var dismiss

    private let signature = PasswordStore.shared.gitSignatureForNow

    var body: some View {
        Form {
            Section("Name".localize()) {
                TextField(signature?.name ?? "", text: $name)
                    .textContentType(.name)
            }
            Section("Email".localize()) {
                TextField(signature?.email ?? "", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        .navigationTitle("GitSignature".localize())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save".localize()) {
                    Task { await save() }
                }
            }
        }
    }

    private func save() async {
        let signatureName = name.isEmpty ? Globals.gitSignatureDefaultName : name
        let signatureEmail = email.isEmpty ? Globals.gitSignatureDefaultEmail : email
        guard GTSignature(name: signatureName, email: signatureEmail, time: nil) != nil else {
            await PromptCenter.shared.present(.error("InvalidNameOrEmail".localize()))
            return
        }
        Defaults.gitSignatureName = name.isEmpty ? nil : name
        Defaults.gitSignatureEmail = email.isEmpty ? nil : email
        dismiss()
    }
}
