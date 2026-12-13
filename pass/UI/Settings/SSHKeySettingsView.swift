import passKit
import SwiftUI

@Observable @MainActor
final class SSHKeySettingsModel {
    private(set) var source: KeySource?
    private(set) var canImportFromFileSharing = false

    @ObservationIgnored private let store = PasswordStore.shared
    @ObservationIgnored private let toasts = ToastCenter.shared
    @ObservationIgnored private let prompts = PromptCenter.shared

    init() {
        refresh()
    }

    func refresh() {
        source = Defaults.gitSSHKeySource
        canImportFromFileSharing = KeyFileManager.PrivateSSH.doesKeyFileExist()
    }

    func importFromFileSharing() async {
        guard canImportFromFileSharing else {
            await prompts.present(.notice(title: "Tips".localize(), message: "SshCopyPrivateKeyToPass.".localize()))
            return
        }
        do {
            try await Task.detached(priority: .userInitiated) {
                try KeyFileManager.PrivateSSH.importKeyFromFileSharing()
            }.value
            Defaults.gitSSHKeySource = .itunes
            Defaults.gitAuthenticationMethod = .key
            toasts.success("Imported".localize())
        } catch {
            await prompts.present(.error(error.localizedDescription))
        }
        refresh()
        SettingsModel.shared.refresh()
    }

    func removeKeys() async {
        let answer = await prompts.present(.confirm(title: "RemoveSShKeys".localize(), confirmTitle: "Remove".localize(), destructive: true))
        guard answer == .confirmed else {
            return
        }
        store.removeGitSSHKeys()
        Defaults.gitSSHKeySource = nil
        Defaults.gitAuthenticationMethod = .password
        refresh()
        SettingsModel.shared.refresh()
    }
}

@MainActor
struct SSHKeySettingsView: View {
    @State private var model = SSHKeySettingsModel()

    var body: some View {
        List {
            Section("SSHKey".localize()) {
                Text(model.source == nil ? "NotSet".localize() : "On".localize())
                    .foregroundStyle(model.source == nil ? .secondary : .primary)
            }

            Section {
                NavigationLink(value: SettingsRoute.importSSHKey) {
                    Label("Import".localize(), systemImage: "square.and.arrow.down")
                }
                Button {
                    Task { await model.importFromFileSharing() }
                } label: {
                    Label("ITunesFileSharing".localize() + " (" + (model.canImportFromFileSharing ? "Import".localize() : "Tips".localize()) + ")", systemImage: "folder")
                }
            }

            if model.source != nil {
                Section {
                    Button("RemoveSShKeys".localize(), role: .destructive) {
                        Task { await model.removeKeys() }
                    }
                }
            }
        }
        .navigationTitle("SSHKey".localize())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.refresh() }
    }
}
