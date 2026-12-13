import ObjectiveGit
import passKit
import SwiftUI

@Observable @MainActor
final class GitRepositorySettingsModel {
    var gitURLText = Defaults.gitURL.absoluteString
    var usernameText = Defaults.gitUsername
    var branchText = Defaults.gitBranchName
    private(set) var hasSSHKey = false

    var authenticationMethod = Defaults.gitAuthenticationMethod {
        didSet {
            Defaults.gitAuthenticationMethod = authenticationMethod
        }
    }

    @ObservationIgnored private let store: PasswordStore
    @ObservationIgnored private let keychain: AppKeychain
    @ObservationIgnored private let toasts: ToastCenter
    @ObservationIgnored private let prompts: PromptCenter

    init(store: PasswordStore = .shared, keychain: AppKeychain = .shared, toasts: ToastCenter? = nil, prompts: PromptCenter? = nil) {
        self.store = store
        self.keychain = keychain
        self.toasts = toasts ?? .shared
        self.prompts = prompts ?? .shared
        refreshSSHKey()
    }

    func refreshSSHKey() {
        hasSSHKey = keychain.contains(key: SSHKey.PRIVATE.getKeychainKey())
        if authenticationMethod == .key, !hasSSHKey {
            authenticationMethod = .password
        }
    }

    func select(_ method: GitAuthenticationMethod) async {
        if method == .key, !hasSSHKey {
            authenticationMethod = .password
            await prompts.present(.error("PleaseSetupSshKeyFirst.".localize(), title: "CannotSelectSshKey".localize()))
            return
        }
        authenticationMethod = method
    }

    /// Returns true once the repository is cloned and the user answered the credential question.
    func save() async -> Bool {
        guard let url = URL(string: gitURLText.trimmed) else {
            await reject("SetGitRepositoryUrl")
            return false
        }
        let branch = branchText.trimmed
        guard !branch.isEmpty else {
            await reject("SpecifyBranchName.")
            return false
        }

        if let scheme = url.scheme {
            switch scheme {
            case "http", "https", "ssh":
                if let urlUsername = url.user, urlUsername != usernameText.trimmed {
                    await reject("CheckEnteredUsername.")
                    return false
                }
            case "file":
                break
            default:
                await prompts.present(.error("Protocol is not supported", title: "CannotSave".localize()))
                return false
            }
        }

        let username = (url.user ?? usernameText).trimmed
        if store.repositoryExists() {
            let answer = await prompts.present(
                .confirm(title: "Overwrite?".localize(), message: "OperationWillOverwriteData.".localize(), confirmTitle: "Overwrite".localize(), destructive: true)
            )
            guard answer == .confirmed else {
                return false
            }
        }
        return await clone(url: url, branch: branch, username: username)
    }

    private func reject(_ messageKey: String) async {
        await prompts.present(.error(messageKey.localize(), title: "CannotSave".localize()))
    }

    private func clone(url: URL, branch: String, username: String) async -> Bool {
        Defaults.gitURL = url
        Defaults.gitBranchName = branch
        Defaults.gitUsername = username
        // Remember git credential password/passphrase temporarily, ask whether users want this after a successful clone.
        Defaults.isRememberGitCredentialPassphraseOn = true

        let credential = GitCredential.from(authenticationMethod: Defaults.gitAuthenticationMethod, userName: username, keyStore: keychain)
        let store = store
        let toasts = toasts
        let prompts = prompts
        let passwordProvider: GitCredential.PasswordProvider = { message, lastPassword in
            prompts.requestText(title: "Password".localize(), message: message, initial: lastPassword ?? "", secure: true)
        }

        toasts.show("Cloning Remote Repository")
        do {
            try await Task.detached(priority: .userInitiated) {
                try store.cloneRepository(
                    remoteRepoURL: url,
                    branchName: branch,
                    options: credential.getCredentialOptions(passwordProvider: passwordProvider),
                    transferProgressBlock: { progress, _ in
                        let value = Float(progress.pointee.received_objects) / Float(progress.pointee.total_objects)
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated { toasts.progress(value, text: "Cloning Remote Repository") }
                        }
                    },
                    checkoutProgressBlock: { _, completed, total in
                        let value = Float(completed) / Float(total)
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated { toasts.progress(value, text: "CheckingOutBranch".localize(branch)) }
                        }
                    }
                )
            }.value
        } catch {
            toasts.dismiss()
            store.eraseStoreData()
            await prompts.present(.error(Self.message(for: error as NSError)))
            return false
        }

        let gpgIDFile = store.storeURL.appendingPathComponent(".gpg-id").path
        guard FileManager.default.fileExists(atPath: gpgIDFile) else {
            toasts.dismiss()
            store.eraseStoreData()
            await prompts.present(.error("NoProperPassRepo.".localize()))
            return false
        }

        toasts.dismiss()
        let remember = await prompts.present(
            .confirm(title: "Done".localize(), message: "WantToSaveGitCredential?".localize(), confirmTitle: "Yes".localize(), destructive: true)
        )
        if remember == .confirmed {
            Defaults.isRememberGitCredentialPassphraseOn = true
        } else {
            Defaults.isRememberGitCredentialPassphraseOn = false
            store.gitPassword = nil
            store.gitSSHPrivateKeyPassphrase = nil
        }
        return true
    }

    static func message(for error: NSError) -> String {
        var message = error.localizedDescription
        if let underlyingError = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            message = "\(message)\n\("UnderlyingError".localize(underlyingError.localizedDescription))"
        }
        return message
    }
}

@MainActor
struct GitRepositorySettingsView: View {
    @State private var model = GitRepositorySettingsModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("GitRepositoryURL".localize(), text: $model.gitURLText)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Username".localize(), text: $model.usernameText)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text(
                    """
                    https://example.com[:port]/project.git
                    ssh://[user@]server[:port]/project.git
                    [user@]server:project.git (no scheme)
                    """
                )
            }

            Section("BranchName".localize()) {
                TextField("BranchName".localize(), text: $model.branchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("AuthenticationMethod".localize()) {
                authenticationRow("Password".localize(), method: .password, enabled: true)
                authenticationRow("SSHKey".localize(), method: .key, enabled: model.hasSSHKey)
                NavigationLink(value: SettingsRoute.sshKey) {
                    Text("SSHKey".localize() + " …")
                }
            }

            Section {
                Button("Clone".localize()) {
                    Task {
                        if await model.save() {
                            SettingsModel.shared.refresh()
                            dismiss()
                        }
                    }
                }
            }
        }
        .navigationTitle("GitServer".localize())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.refreshSSHKey() }
    }

    private func authenticationRow(_ title: String, method: GitAuthenticationMethod, enabled: Bool) -> some View {
        Button {
            Task { await model.select(method) }
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(enabled ? Color.primary : Color.secondary)
                Spacer()
                if model.authenticationMethod == method {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(model.authenticationMethod == method ? .isSelected : [])
    }
}
