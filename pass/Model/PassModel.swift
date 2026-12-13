import Foundation
import ObjectiveGit
import passKit
import UIKit
import YubiKit

enum AppTab: Hashable {
    case passwords
    case settings
    case search
}

enum SyncState: Equatable {
    case idle
    case syncing
}

enum ModelError: Error, LocalizedError {
    case missingKey(AppError)
    case passwordDoesNotExist
    case cancelled

    var errorDescription: String? {
        switch self {
        case let .missingKey(error):
            error.localizedDescription
        case .passwordDoesNotExist:
            "PasswordDoesNotExist".localize()
        case .cancelled:
            nil
        }
    }
}

/// Remembers answers for the length of one batch operation so the user is asked once, not once per entry.
final class PassphraseSession: @unchecked Sendable {
    private let lock = NSLock()
    private var passphrases: [String: String] = [:]
    private var storedPin: String?

    var pin: String? {
        get { lock.withLock { storedPin } }
        set { lock.withLock { storedPin = newValue } }
    }

    func passphrase(for keyID: String) -> String? {
        lock.withLock { passphrases[keyID] }
    }

    func store(passphrase: String, for keyID: String) {
        lock.withLock { passphrases[keyID] = passphrase }
    }
}

/// Observable facade over `PasswordStore.shared` for the SwiftUI layer.
@Observable @MainActor
final class PassModel {
    static let shared = PassModel()

    let store: PasswordStore

    var selectedTab: AppTab = .passwords
    var filter: ListFilter = .all
    var searchText = ""
    var searchScope: SearchBarScope = Defaults.searchDefault ?? .all

    private(set) var showFolders = Defaults.isShowFolderOn
    private(set) var hideImages = Defaults.isHidePasswordImagesOn
    private(set) var rowLayout = RowLayout.current
    private(set) var syncState: SyncState = .idle
    private(set) var lastSyncedText: String
    private(set) var numberOfLocalCommits: Int?
    private(set) var revision = 0
    private(set) var searchRequestToken = 0
    private(set) var detailDiscardToken = 0
    private(set) var detailDisplayToken = 0

    @ObservationIgnored private var sectionCache: [String: [PasswordSection]] = [:]
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private let toasts: ToastCenter
    @ObservationIgnored private let prompts: PromptCenter

    init(
        store: PasswordStore = .shared,
        toasts: ToastCenter? = nil,
        prompts: PromptCenter? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.store = store
        self.toasts = toasts ?? .shared
        self.prompts = prompts ?? .shared
        self.lastSyncedText = store.lastSyncedTimeString
        self.numberOfLocalCommits = store.localCommitCount()
        observeNotifications(on: notificationCenter)
    }

    // MARK: - Listing

    var sections: [PasswordSection] {
        sections(parentPath: nil)
    }

    /// Sections for one directory level, or for all passwords when folders are off or a search spans everything.
    func sections(parentPath: String?) -> [PasswordSection] {
        let cache = PasswordMetadataCache.shared
        let metadata = rowLayout.needsMetadata ? cache.entries : [:]
        let key = [
            String(revision), parentPath ?? "", "\(filter)", searchText, String(searchScope.rawValue), String(showFolders),
            rowLayout.rawValue, String(cache.generation),
        ].joined(separator: "\u{1F}")
        if let cached = sectionCache[key] {
            return cached
        }
        let entities = fetchEntities(parentPath: parentPath)
        let result = PasswordTree.sections(from: entities, filter: filter, search: searchText, layout: rowLayout, metadata: metadata)
        if sectionCache.count > 16 {
            sectionCache.removeAll()
        }
        sectionCache[key] = result
        return result
    }

    var isSearching: Bool {
        !searchText.isEmpty
    }

    func folderExists(path: String) -> Bool {
        store.fetchPasswordEntity(with: path) != nil
    }

    func beginSearch() {
        searchScope = Defaults.searchDefault ?? .all
    }

    func reload() {
        showFolders = Defaults.isShowFolderOn
        hideImages = Defaults.isHidePasswordImagesOn
        rowLayout = RowLayout.current
        pruneMetadata()
        refreshSyncInfo()
        sectionCache.removeAll()
        revision += 1
    }

    func delete(_ entry: PasswordTableEntry) throws {
        try store.delete(passwordEntity: entry.passwordEntity)
    }

    private func fetchEntities(parentPath: String?) -> [PasswordEntity] {
        let spansAll = !showFolders || (isSearching && searchScope == .all)
        if spansAll {
            return store.fetchPasswordEntityCoreData(withDir: false)
        }
        let parent = parentPath.flatMap { store.fetchPasswordEntity(with: $0) }
        return store.fetchPasswordEntityCoreData(parent: parent)
    }

    /// Deleted and renamed entries leave stale paths behind in the metadata cache.
    private func pruneMetadata() {
        guard rowLayout.needsMetadata, !PasswordMetadataCache.shared.isEmpty else {
            return
        }
        let paths = Set(store.fetchPasswordEntityCoreData(withDir: false).filter { !$0.isDir }.map(\.path))
        PasswordMetadataCache.shared.prune(keeping: paths)
    }

    private func refreshSyncInfo() {
        lastSyncedText = store.lastSyncedTimeString
        numberOfLocalCommits = store.localCommitCount()
    }

    // MARK: - Notifications

    private func observeNotifications(on center: NotificationCenter) {
        observe(.passwordStoreUpdated, on: center) { $0.reload() }
        observe(.passwordStoreErased, on: center) {
            PasswordMetadataCache.shared.removeAll()
            $0.reload()
        }
        observe(.passwordStoreChangeDiscarded, on: center) { $0.detailDiscardToken += 1 }
        observe(.passwordStoreSyncSucceeded, on: center) { $0.refreshSyncInfo() }
        observe(.passwordDisplaySettingChanged, on: center) { $0.reload() }
        observe(.passwordDetailDisplaySettingChanged, on: center) { $0.detailDisplayToken += 1 }
        // A Siri shortcut can change the store while the app is in the background.
        observe(UIApplication.willEnterForegroundNotification, on: center) { $0.reload() }
        observe(.passwordSearch, on: center) { $0.searchRequestToken += 1 }
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter, handler: @escaping @MainActor (PassModel) -> Void) {
        observers.append(Task { [weak self] in
            for await _ in center.notifications(named: name) {
                guard let self else {
                    return
                }
                handler(self)
            }
        })
    }

    // MARK: - Decrypt, add, edit

    func decrypt(path: String, keyID: String? = nil, session: PassphraseSession? = nil) async throws -> Password {
        if Defaults.isYubiKeyEnabled, YubiKitDeviceCapabilities.supportsISO7816NFCTags {
            return try await decryptWithYubiKey(path: path, session: session)
        }
        let store = store
        let requestPassphrase = makePassphraseHandler(session: session)
        do {
            return try await Task.detached(priority: .userInitiated) {
                try store.decrypt(path: path, keyID: keyID, requestPGPKeyPassphrase: requestPassphrase)
            }.value
        } catch let error as AppError {
            throw Self.map(error)
        }
    }

    func copyPassword(path: String) async throws {
        let password = try await decrypt(path: path)
        SecurePasteboard.shared.copy(textToCopy: password.password)
        toasts.success("PasswordCopiedToPasteboard.".localize())
    }

    @discardableResult
    func add(_ password: Password, keyID: String? = nil) async throws -> PasswordEntity? {
        let store = store
        do {
            return try await Task.detached(priority: .userInitiated) {
                try store.add(password: password, keyID: keyID)
            }.value
        } catch let error as AppError {
            throw Self.map(error)
        }
    }

    @discardableResult
    func edit(_ entity: PasswordEntity, with password: Password, keyID: String? = nil) async throws -> PasswordEntity? {
        do {
            return try store.edit(passwordEntity: entity, password: password, keyID: keyID)
        } catch let error as AppError {
            throw Self.map(error)
        }
    }

    private static func map(_ error: AppError) -> Error {
        switch error {
        case .pgpPublicKeyNotFound, .pgpPrivateKeyNotFound:
            ModelError.missingKey(error)
        default:
            error
        }
    }

    // The closure runs on the decrypting thread and blocks it until the user answers.
    private func makePassphraseHandler(session: PassphraseSession? = nil) -> (String) -> String {
        let prompts = prompts
        return { keyID in
            if let cached = session?.passphrase(for: keyID) {
                return cached
            }
            let title = keyID.isEmpty ? "Passphrase".localize() : "Passphrase".localize() + " (\(keyID.suffix(8)))"
            let keychainKey = AppKeychain.getPGPKeyPassphraseKey(keyID: keyID)
            let answer = prompts.requestText(
                title: title,
                message: "FillInPgpPassphrase.".localize(),
                initial: AppKeychain.shared.get(for: keychainKey) ?? "",
                secure: true
            )
            if let answer, Defaults.isRememberPGPPassphraseOn {
                AppKeychain.shared.add(string: answer, for: keychainKey)
            }
            if let answer {
                session?.store(passphrase: answer, for: keyID)
            }
            return answer ?? ""
        }
    }

    private func decryptWithYubiKey(path: String, session: PassphraseSession? = nil) async throws -> Password {
        guard let entity = store.fetchPasswordEntity(with: path),
              let encryptedData = try? Data(contentsOf: entity.fileURL(in: store.storeURL)) else {
            throw ModelError.passwordDoesNotExist
        }
        let pin: String
        if let cached = session?.pin {
            pin = cached
        } else {
            let answer = await prompts.present(.text(title: "YubiKey PIN", message: "Verify YubiKey OpenPGP PIN.", secure: true))
            guard case let .text(entered) = answer else {
                throw ModelError.cancelled
            }
            pin = entered
            session?.pin = entered
        }
        let decryptedData: Data
        do {
            decryptedData = try await PasswordYubiKeyDecryptor().yubiKeyDecrypt(encryptedData: encryptedData, pin: pin)
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.yubiKey(.other(message: error.localizedDescription))
        }
        guard let plainText = String(data: decryptedData, encoding: .utf8) else {
            throw AppError.yubiKey(.decipher(message: "Failed to convert plaintext to string."))
        }
        return Password(name: entity.name, path: entity.path, plainText: plainText)
    }

    // MARK: - Sync

    func sync() async {
        guard store.repositoryExists() else {
            try? await Task.sleep(for: .milliseconds(800))
            await prompts.present(.error("NoPasswordStore.".localize()))
            return
        }
        guard syncState == .idle else {
            return
        }
        syncState = .syncing
        defer { syncState = .idle }

        toasts.show("SyncingPasswordStore".localize())
        let credential = GitCredential.from(authenticationMethod: Defaults.gitAuthenticationMethod, userName: Defaults.gitUsername, keyStore: AppKeychain.shared)
        let store = store
        let toasts = toasts
        let promptForPassword = makeGitPasswordProvider()
        do {
            try await Task.detached(priority: .userInitiated) {
                let pullOptions = credential.getCredentialOptions(passwordProvider: promptForPassword)
                try store.pullRepository(options: pullOptions) { progress, _ in
                    let value = Float(progress.pointee.received_objects) / Float(progress.pointee.total_objects)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { toasts.progress(value, text: "PullingFromRemoteRepository".localize()) }
                    }
                }
                if (store.localCommitCount() ?? 0) > 0 {
                    let pushOptions = credential.getCredentialOptions(passwordProvider: promptForPassword)
                    try store.pushRepository(options: pushOptions) { current, total, _, _ in
                        let value = Float(current) / Float(total)
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated { toasts.progress(value, text: "PushingToRemoteRepository".localize()) }
                        }
                    }
                }
            }.value
            NotificationCenter.default.post(name: .passwordStoreSyncSucceeded, object: nil)
            toasts.success("Done".localize())
        } catch {
            credential.delete()
            toasts.dismiss()
            let message = Self.syncErrorMessage(for: error as NSError)
            try? await Task.sleep(for: .milliseconds(800))
            await prompts.present(.error(message))
        }
    }

    private func makeGitPasswordProvider() -> GitCredential.PasswordProvider {
        let prompts = prompts
        return { message, lastPassword in
            prompts.requestText(title: "Password".localize(), message: message, initial: lastPassword ?? "", secure: true)
        }
    }

    static func syncErrorMessage(for error: NSError) -> String {
        var message = error.localizedDescription
        if let underlyingError = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            message = message | "UnderlyingError".localize(underlyingError.localizedDescription)
            if underlyingError.localizedDescription.contains("WrongPassphrase".localize()) {
                message = message | "RecoverySuggestion.".localize()
            }
        }
        if let mergeConflictFiles = error.userInfo[GTPullMergeConflictedFiles] as? NSArray {
            message = message | "MergeConflictError".localize(mergeConflictFiles.componentsJoined(by: ", "))
        }
        return message
    }
}
