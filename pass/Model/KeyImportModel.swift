import Foundation
import passKit

enum KeyKind {
    case pgp
    case sshPrivate

    var slots: [KeySlot] {
        switch self {
        case .pgp:
            [.pgpPublic, .pgpPrivate]
        case .sshPrivate:
            [.sshPrivate]
        }
    }
}

enum KeySlot: Hashable {
    case pgpPublic
    case pgpPrivate
    case sshPrivate

    var scannableType: ScannableKeyType {
        switch self {
        case .pgpPublic:
            .pgpPublic
        case .pgpPrivate:
            .pgpPrivate
        case .sshPrivate:
            .sshPrivate
        }
    }

    var titleKey: String {
        switch self {
        case .pgpPublic:
            "PublicKey"
        case .pgpPrivate, .sshPrivate:
            "PrivateKey"
        }
    }

    var urlPlaceholderKey: String {
        self == .pgpPublic ? "PublicKeyURL" : "PrivateKeyURL"
    }
}

enum KeySourceChoice: CaseIterable, Identifiable {
    case file
    case url
    case armor
    case qr

    var id: Self { self }

    /// The value persisted in `Defaults`. Scanned QR codes yield armor text.
    var keySource: KeySource {
        switch self {
        case .file:
            .file
        case .url:
            .url
        case .armor, .qr:
            .armor
        }
    }
}

struct KeyImportError: LocalizedError {
    let title: String
    let message: String

    var errorDescription: String? {
        message
    }
}

struct SlotInput: Equatable {
    var urlText = ""
    var armorText = ""
    var fileName: String?
    var fileContent: String?
}

/// Everything the import touches outside the model, so tests can run without the keychain and `Defaults`.
struct KeyImportEnvironment {
    var publicPGP: KeyFileManager
    var privatePGP: KeyFileManager
    var privateSSH: KeyFileManager
    var isYubiKeyEnabled: () -> Bool
    var storedURL: (KeySlot) -> URL?
    var storeURLs: (_ publicKey: URL?, _ privateKey: URL?, _ ssh: URL?) -> Void
    var beginPGPImport: (KeySource) -> Void
    var finishPGPImport: () throws -> Void
    var finishSSHImport: (KeySource) -> Void

    static var live: KeyImportEnvironment {
        KeyImportEnvironment(
            publicPGP: .PublicPGP,
            privatePGP: .PrivatePGP,
            privateSSH: .PrivateSSH,
            isYubiKeyEnabled: { Defaults.isYubiKeyEnabled },
            storedURL: { slot in
                switch slot {
                case .pgpPublic:
                    Defaults.pgpPublicKeyURL
                case .pgpPrivate:
                    Defaults.pgpPrivateKeyURL
                case .sshPrivate:
                    Defaults.gitSSHPrivateKeyURL
                }
            },
            storeURLs: { publicKey, privateKey, ssh in
                if let publicKey {
                    Defaults.pgpPublicKeyURL = publicKey
                }
                if let privateKey {
                    Defaults.pgpPrivateKeyURL = privateKey
                }
                if let ssh {
                    Defaults.gitSSHPrivateKeyURL = ssh
                }
            },
            beginPGPImport: { source in
                Defaults.pgpKeySource = source
                // A new key invalidates every remembered passphrase.
                AppKeychain.shared.removeAllContent(withPrefix: Globals.pgpKeyPassphrase)
            },
            finishPGPImport: { try PGPAgent.shared.initKeys() },
            finishSSHImport: { source in
                Defaults.gitSSHKeySource = source
                Defaults.gitAuthenticationMethod = .key
            }
        )
    }
}

@Observable @MainActor
final class KeyImportModel {
    let kind: KeyKind
    var source: KeySourceChoice = .file
    var inputs: [KeySlot: SlotInput]
    var error: String?
    private(set) var isImporting = false
    private(set) var completionToken = 0
    private(set) var afterImportNotice: (title: String, message: String)?

    @ObservationIgnored private let environment: KeyImportEnvironment
    @ObservationIgnored private let toasts: ToastCenter
    @ObservationIgnored private var scanner = QRKeyScanner(keyType: .pgpPublic)
    @ObservationIgnored private var scanningSlot: KeySlot?

    init(kind: KeyKind, environment: KeyImportEnvironment = .live, toasts: ToastCenter? = nil) {
        self.kind = kind
        self.environment = environment
        self.toasts = toasts ?? .shared
        var inputs: [KeySlot: SlotInput] = [:]
        for slot in kind.slots {
            inputs[slot] = SlotInput(urlText: environment.storedURL(slot)?.absoluteString ?? "")
        }
        self.inputs = inputs
    }

    var slots: [KeySlot] {
        kind.slots
    }

    func input(for slot: KeySlot) -> SlotInput {
        inputs[slot] ?? SlotInput()
    }

    func isRequired(_ slot: KeySlot) -> Bool {
        slot != .pgpPrivate || !environment.isYubiKeyEnabled()
    }

    // MARK: - Files

    func pickFile(_ url: URL, for slot: KeySlot) {
        let fileName = url.lastPathComponent
        do {
            // The picker hands out security-scoped URLs.
            guard url.startAccessingSecurityScopedResource() else {
                throw AppError.readingFile(fileName: fileName)
            }
            defer { url.stopAccessingSecurityScopedResource() }
            let content = try String(contentsOf: url, encoding: .ascii)
            inputs[slot, default: SlotInput()].fileName = fileName
            inputs[slot, default: SlotInput()].fileContent = content
            error = nil
        } catch {
            let message = "FileCannotBeImported.".localize(fileName) | "UnderlyingError".localize(error.localizedDescription)
            self.error = message
        }
    }

    // MARK: - QR

    func beginScan(slot: KeySlot) {
        scanningSlot = slot
        scanner = QRKeyScanner(keyType: slot.scannableType)
    }

    /// Matches `QRScannerControllerDelegate.checkScannedOutput(line:)`.
    func scan(segment: String) -> (accepted: Bool, message: String) {
        scanner.add(segment: segment).unrolled
    }

    /// Matches `QRScannerControllerDelegate.handleScannedOutput(line:)`: PGP appends, SSH replaces.
    func finishScan() {
        guard let slot = scanningSlot else {
            return
        }
        let key = scanner.scannedKey
        switch slot {
        case .pgpPublic, .pgpPrivate:
            inputs[slot, default: SlotInput()].armorText += key
        case .sshPrivate:
            inputs[slot, default: SlotInput()].armorText = key
        }
        scanningSlot = nil
    }

    // MARK: - Import

    /// True when the SSH key URL is plain http, which the old flow confirmed before importing.
    var needsInsecureURLConfirmation: Bool {
        kind == .sshPrivate
            && source == .url
            && URL(string: input(for: .sshPrivate).urlText.trimmed)?.scheme?.lowercased() == "http"
    }

    func importKey() async throws {
        error = nil
        afterImportNotice = nil
        let work: @Sendable () throws -> Void
        do {
            work = try makeImport()
        } catch let validation {
            error = validation.localizedDescription
            throw validation
        }

        isImporting = true
        defer { isImporting = false }
        if kind == .pgp {
            toasts.show("FetchingPgpKey".localize())
        }
        do {
            try await Task.detached(priority: .userInitiated, operation: work).value
        } catch {
            toasts.dismiss()
            self.error = error.localizedDescription
            throw error
        }
        toasts.success((kind == .pgp ? "Success" : "Imported").localize())
        afterImportNotice = notice()
        completionToken += 1
    }

    private func notice() -> (title: String, message: String)? {
        guard kind == .pgp else {
            return nil
        }
        switch source {
        case .file:
            return ("RememberToRemoveKey".localize(), "RememberToRemoveKeyFromLocation.".localize())
        case .url:
            return ("RememberToRemoveKey".localize(), "RememberToRemoveKeyFromServer.".localize())
        case .armor, .qr:
            return nil
        }
    }

    private func makeImport() throws -> @Sendable () throws -> Void {
        let environment = environment
        switch (kind, source.keySource) {
        case (.pgp, .file):
            let publicKey = try fileContent(.pgpPublic)
            let privateKey = try optionalPrivate({ try fileContent(.pgpPrivate) }, isEmpty: input(for: .pgpPrivate).fileContent == nil)
            return {
                environment.beginPGPImport(.file)
                try environment.publicPGP.importKey(from: publicKey)
                if let privateKey {
                    try environment.privatePGP.importKey(from: privateKey)
                }
                try environment.finishPGPImport()
            }
        case (.pgp, .url):
            let publicURL = try keyURL(.pgpPublic, titleKey: "CannotSavePgpKey", missingKey: "SetPgpKeyUrlsFirst.")
            let privateURL = try optionalPrivate(
                { try keyURL(.pgpPrivate, titleKey: "CannotSavePgpKey", missingKey: "SetPgpKeyUrlsFirst.") },
                isEmpty: input(for: .pgpPrivate).urlText.trimmed.isEmpty
            )
            return {
                environment.beginPGPImport(.url)
                if let privateURL {
                    environment.storeURLs(nil, privateURL, nil)
                    try environment.privatePGP.importKey(from: privateURL)
                }
                environment.storeURLs(publicURL, nil, nil)
                try environment.publicPGP.importKey(from: publicURL)
                try environment.finishPGPImport()
            }
        case (.pgp, _):
            let publicKey = try armor(.pgpPublic, missingKey: "SetPublicKey.")
            let privateKey = try optionalPrivate({ try armor(.pgpPrivate, missingKey: "SetPrivateKey.") }, isEmpty: input(for: .pgpPrivate).armorText.isEmpty)
            return {
                environment.beginPGPImport(.armor)
                try environment.publicPGP.importKey(from: publicKey)
                if let privateKey {
                    try environment.privatePGP.importKey(from: privateKey)
                }
                try environment.finishPGPImport()
            }
        case (.sshPrivate, .file):
            let content = try fileContent(.sshPrivate, missingKey: "SetPrivateKeyUrl.", titleKey: "CannotSave")
            return {
                try environment.privateSSH.importKey(from: content)
                environment.finishSSHImport(.file)
            }
        case (.sshPrivate, .url):
            let url = try keyURL(.sshPrivate, titleKey: "CannotSave", missingKey: "SetPrivateKeyUrl.")
            return {
                environment.storeURLs(nil, nil, url)
                try environment.privateSSH.importKey(from: url)
                environment.finishSSHImport(.url)
            }
        case (.sshPrivate, _):
            let content = try armor(.sshPrivate, missingKey: "SetPrivateKey.")
            return {
                try environment.privateSSH.importKey(from: content)
                environment.finishSSHImport(.armor)
            }
        }
    }

    private static func invalid(_ titleKey: String, _ messageKey: String) -> KeyImportError {
        KeyImportError(title: titleKey.localize(), message: messageKey.localize())
    }

    private func fileContent(_ slot: KeySlot, missingKey: String = "KeyFileNotSet.", titleKey: String = "CannotSavePgpKey") throws -> String {
        guard let content = input(for: slot).fileContent else {
            throw Self.invalid(titleKey, missingKey)
        }
        return content
    }

    private func armor(_ slot: KeySlot, missingKey: String, titleKey: String = "CannotSave") throws -> String {
        let text = input(for: slot).armorText
        guard !text.isEmpty else {
            throw Self.invalid(titleKey, missingKey)
        }
        return text
    }

    private func keyURL(_ slot: KeySlot, titleKey: String, missingKey: String) throws -> URL {
        guard let url = URL(string: input(for: slot).urlText.trimmed) else {
            throw Self.invalid(titleKey, missingKey)
        }
        guard url.scheme == "https" || url.scheme == "http" else {
            throw Self.invalid(titleKey, "UseEitherHttpsOrHttp.")
        }
        return url
    }

    /// The private PGP key is optional while a YubiKey holds it; an untouched field then means "skip".
    private func optionalPrivate<T>(_ read: () throws -> T, isEmpty: Bool) throws -> T? {
        if !isRequired(.pgpPrivate), isEmpty {
            return nil
        }
        return try read()
    }
}
