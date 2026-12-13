import Foundation
import UIKit
import passKit
import YubiKit

enum SettingsRoute: Hashable {
    case gitRepository
    case gitConfig
    case commitLogs
    case pgpKey
    case importPGPKey
    case sshKey
    case importSSHKey
    case general
    case passcode
    case advanced
    case about
    case aboutRepository
    case gitDiagnostics
    case openSourceComponents
    case specialThanks

    /// Screens that must sit below this one, so a deep link still has a sensible back stack.
    var ancestors: [SettingsRoute] {
        switch self {
        case .importPGPKey:
            [.pgpKey]
        case .importSSHKey:
            [.gitRepository, .sshKey]
        case .gitConfig:
            [.advanced]
        case .aboutRepository:
            [.general]
        case .commitLogs, .gitDiagnostics:
            [.general, .aboutRepository]
        case .openSourceComponents, .specialThanks:
            [.about]
        default:
            []
        }
    }
}

/// Observable state behind the settings root. Values come from `Defaults` and the store, which are not observable themselves,
/// so they are re-read when the store notifications fire and whenever the screen appears.
@Observable @MainActor
final class SettingsModel {
    static let shared = SettingsModel()

    var path: [SettingsRoute] = []

    private(set) var gitHost = ""
    private(set) var gitPath = ""
    private(set) var branchName = ""
    private(set) var authenticationText = ""
    private(set) var hasRepository = false
    private(set) var lastSyncedText = ""
    private(set) var pgpKeyLabel = ""
    private(set) var sshKeyLabel = ""
    private(set) var hasPasscode = false

    var isYubiKeyEnabled = Defaults.isYubiKeyEnabled {
        didSet {
            guard oldValue != isYubiKeyEnabled else {
                return
            }
            Defaults.isYubiKeyEnabled = isYubiKeyEnabled
            pgpKeyLabel = Self.makePGPKeyLabel()
        }
    }

    var supportsYubiKey: Bool {
        YubiKitDeviceCapabilities.supportsISO7816NFCTags
    }

    @ObservationIgnored private let store: PasswordStore
    @ObservationIgnored private var observers: [Task<Void, Never>] = []

    init(store: PasswordStore = .shared, notificationCenter: NotificationCenter = .default) {
        self.store = store
        refresh()
        for name in [Notification.Name.passwordStoreUpdated, .passwordStoreErased, .passwordStoreChangeDiscarded, .passwordStoreSyncSucceeded, UIApplication.willEnterForegroundNotification] {
            observers.append(Task { [weak self] in
                for await _ in notificationCenter.notifications(named: name) {
                    guard let self else {
                        return
                    }
                    refresh()
                }
            })
        }
    }

    func open(_ route: SettingsRoute) {
        path = route.ancestors + [route]
    }

    func refresh() {
        let location = GitRepositoryLocation(url: Defaults.gitURL)
        gitHost = location.host
        gitPath = location.path
        authenticationText = Self.makeAuthenticationText()
        branchName = Defaults.gitBranchName
        hasRepository = store.repositoryExists()
        lastSyncedText = store.lastSyncedTimeString
        pgpKeyLabel = Self.makePGPKeyLabel()
        sshKeyLabel = Defaults.gitSSHKeySource == nil ? "NotSet".localize() : "On".localize()
        hasPasscode = PasscodeLock.shared.hasPasscode
        let yubiKey = Defaults.isYubiKeyEnabled
        if yubiKey != isYubiKeyEnabled {
            isYubiKeyEnabled = yubiKey
        }
    }

    static func makeAuthenticationText() -> String {
        GitRepositoryLocation.authenticationText(
            method: Defaults.gitAuthenticationMethod,
            username: Defaults.gitUsername,
            hasSSHKey: Defaults.gitSSHKeySource != nil
        )
    }

    static func makePGPKeyLabel() -> String {
        var label = "NotSet".localize()
        let keyIDs = (try? PGPAgent.shared.getShortKeyID()) ?? []
        if keyIDs.count == 1 {
            label = keyIDs.first ?? ""
        } else if keyIDs.count > 1 {
            label = "Multiple"
        }
        if Defaults.isYubiKeyEnabled {
            label += "+YubiKey"
        }
        return label
    }
}

/// Host and path of the configured remote, including the scp-like form `user@server:project.git` that `URL` cannot parse.
struct GitRepositoryLocation: Equatable {
    let host: String
    let path: String

    init(url: URL) {
        self.init(string: url.absoluteString)
    }

    init(string: String) {
        let text = string.trimmingCharacters(in: .whitespaces)
        if let url = URL(string: text), url.scheme != nil, let host = url.host {
            self.host = host
            self.path = url.path
            return
        }
        if text.contains("://") {
            self.host = ""
            self.path = ""
            return
        }
        var rest = Substring(text)
        if let at = rest.firstIndex(of: "@") {
            rest = rest[rest.index(after: at)...]
        }
        guard let separator = rest.firstIndex(where: { $0 == ":" || $0 == "/" }) else {
            self.host = String(rest)
            self.path = ""
            return
        }
        self.host = String(rest[..<separator])
        let remainder = rest[rest.index(after: separator)...]
        self.path = remainder.hasPrefix("/") ? String(remainder) : "/" + remainder
    }

    static func authenticationText(method: GitAuthenticationMethod, username: String, hasSSHKey: Bool) -> String {
        switch method {
        case .password:
            username.isEmpty ? "Password".localize() : username
        case .key:
            hasSSHKey ? "SSHKey".localize() : "SSHKey".localize() + " (" + "NotSet".localize() + ")"
        }
    }
}
