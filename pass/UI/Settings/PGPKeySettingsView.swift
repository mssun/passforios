import passKit
import SwiftUI

@Observable @MainActor
final class PGPKeySettingsModel {
    private(set) var keyIDs: [String] = []
    private(set) var source: KeySource?
    private(set) var hasStoredKeys = false
    private(set) var canImportFromFileSharing = false

    @ObservationIgnored private let keychain = AppKeychain.shared
    @ObservationIgnored private let toasts = ToastCenter.shared
    @ObservationIgnored private let prompts = PromptCenter.shared

    init() {
        refresh()
    }

    func refresh() {
        keyIDs = (try? PGPAgent.shared.getShortKeyID()) ?? []
        source = Defaults.pgpKeySource
        hasStoredKeys = keychain.contains(key: PGPKey.PUBLIC.getKeychainKey()) || keychain.contains(key: PGPKey.PRIVATE.getKeychainKey())
        canImportFromFileSharing = KeyFileManager.PublicPGP.doesKeyFileExist() && KeyFileManager.PrivatePGP.doesKeyFileExist()
    }

    // Offer the removal also when no key source is set but keys are still around. The key source is gone after
    // reinstalling the app while the keys survive in the keychain, and unusable keys must stay removable.
    var canRemove: Bool {
        source != nil || hasStoredKeys
    }

    func importFromFileSharing() async {
        guard canImportFromFileSharing else {
            await prompts.present(.notice(title: "Tips".localize(), message: "PgpCopyPublicAndPrivateKeyToPass.".localize()))
            return
        }
        let environment = KeyImportEnvironment.live
        toasts.show("FetchingPgpKey".localize())
        do {
            try await Task.detached(priority: .userInitiated) {
                environment.beginPGPImport(.itunes)
                try environment.publicPGP.importKeyFromFileSharing()
                try environment.privatePGP.importKeyFromFileSharing()
                try environment.finishPGPImport()
            }.value
            toasts.success("Success".localize())
        } catch {
            toasts.dismiss()
            await prompts.present(.error(error.localizedDescription))
        }
        refresh()
        SettingsModel.shared.refresh()
    }

    func removeKeys() async {
        let answer = await prompts.present(.confirm(title: "RemovePgpKeys".localize(), confirmTitle: "Remove".localize(), destructive: true))
        guard answer == .confirmed else {
            return
        }
        keychain.removeContent(for: PGPKey.PUBLIC.getKeychainKey())
        keychain.removeContent(for: PGPKey.PRIVATE.getKeychainKey())
        keychain.removeAllContent(withPrefix: Globals.pgpKeyPassphrase)
        PGPAgent.shared.uninitKeys()
        Defaults.pgpKeySource = nil
        refresh()
        SettingsModel.shared.refresh()
    }
}

@MainActor
struct PGPKeySettingsView: View {
    @State private var model = PGPKeySettingsModel()
    private let settings = SettingsModel.shared

    var body: some View {
        List {
            Section("PGPKey".localize()) {
                if model.keyIDs.isEmpty {
                    Text("NotSet".localize())
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.keyIDs, id: \.self) { keyID in
                        Text(keyID)
                            .font(.system(.body, design: .monospaced))
                    }
                }
                if let source = model.source {
                    LabeledContent("KeySource".localize(), value: Self.label(for: source))
                }
            }

            Section {
                NavigationLink(value: SettingsRoute.importPGPKey) {
                    Label("Import".localize(), systemImage: "square.and.arrow.down")
                }
                Button {
                    Task { await model.importFromFileSharing() }
                } label: {
                    Label("ITunesFileSharing".localize() + " (" + (model.canImportFromFileSharing ? "Import".localize() : "Tips".localize()) + ")", systemImage: "folder")
                }
            } footer: {
                if settings.supportsYubiKey {
                    Text("YubiKeyExplanation".localize())
                }
            }

            if model.canRemove {
                Section {
                    Button("RemovePgpKeys".localize(), role: .destructive) {
                        Task { await model.removeKeys() }
                    }
                }
            }
        }
        .navigationTitle("PGPKey".localize())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.refresh() }
    }

    private static func label(for source: KeySource) -> String {
        switch source {
        case .url:
            "DownloadFromUrl".localize()
        case .armor:
            "AsciiArmorEncryptedKey".localize()
        case .file:
            "LoadFromFiles".localize()
        case .itunes:
            "ITunesFileSharing".localize()
        }
    }
}
