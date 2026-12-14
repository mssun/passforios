//
//  PasskeyStore.swift
//  passKit
//

import CryptoKit
import Foundation

public struct PasskeyCandidate: Equatable {
    public let recordIdentifier: String
    public let accountName: String

    public init(recordIdentifier: String, accountName: String) {
        self.recordIdentifier = recordIdentifier
        self.accountName = accountName
    }
}

/// Reads and writes WebAuthn credentials in the existing encrypted password
/// store. Each credential is a `passkey:` JSON line under `passkeys/<rp-id>/`.
public final class PasskeyStore {
    public static let directoryName = "passkeys"

    private let passwordStore: PasswordStore

    public init(passwordStore: PasswordStore = .shared) {
        self.passwordStore = passwordStore
    }

    @discardableResult
    public func save(
        _ credential: PasskeyCredential,
        requestPGPKeyPassphrase: @escaping (String) -> String
    ) throws -> String {
        try credential.validate()
        let relyingPartyID = try PasskeyAuthenticator.normalizedRelyingPartyID(credential.relyingPartyID)
        guard relyingPartyID == credential.relyingPartyID else {
            throw PasskeyError.invalidCredential
        }
        let path = Self.entryPath(
            relyingPartyID: relyingPartyID,
            userName: credential.userName
        )
        let jsonLine = "passkey: \(try credential.compactJSON())"

        if let entity = passwordStore.fetchPasswordEntity(with: path) {
            let existing = try passwordStore.decrypt(
                passwordEntity: entity,
                requestPGPKeyPassphrase: requestPGPKeyPassphrase
            )
            let alreadySaved = Self.credentials(in: existing.plainText).contains {
                $0.credentialID == credential.credentialID
            }
            guard !alreadySaved else {
                return path
            }
            existing.updatePassword(
                name: existing.name,
                path: existing.path,
                plainText: existing.plainText + "\n" + jsonLine
            )
            _ = try passwordStore.edit(passwordEntity: entity, password: existing)
        } else {
            let name = (path as NSString).lastPathComponent.replacingOccurrences(of: ".gpg", with: "")
            let password = Password(name: name, path: path, plainText: "passkey\n\(jsonLine)")
            _ = try passwordStore.add(password: password)
        }
        return path
    }

    /// Lists account labels from the plaintext store paths without decrypting credentials.
    public func candidates(for relyingPartyID: String) throws -> [PasskeyCandidate] {
        let rpID = try PasskeyAuthenticator.normalizedRelyingPartyID(relyingPartyID)
        let prefix = "\(Self.directoryName)/\(rpID)/"
        return passwordStore.fetchPasswordEntityCoreData(withDir: false)
            .filter { $0.path.hasPrefix(prefix) }
            .map { entity in
                PasskeyCandidate(
                    recordIdentifier: entity.path,
                    accountName: Self.accountName(forEntryPath: entity.path)
                )
            }
    }

    /// Decrypts one selected entry, keeping other accounts in the RP subtree closed.
    public func credentials(
        inEntryWithPath entryPath: String,
        relyingPartyID: String,
        requestPGPKeyPassphrase: @escaping (String) -> String
    ) throws -> [PasskeyCredential] {
        let rpID = try PasskeyAuthenticator.normalizedRelyingPartyID(relyingPartyID)
        guard entryPath.hasPrefix("\(Self.directoryName)/\(rpID)/"),
              let entity = passwordStore.fetchPasswordEntity(with: entryPath),
              !entity.isDir else {
            throw PasskeyError.credentialNotFound
        }
        let password = try passwordStore.decrypt(
            passwordEntity: entity,
            requestPGPKeyPassphrase: requestPGPKeyPassphrase
        )
        let credentials = Self.credentials(in: password.plainText).filter {
            $0.relyingPartyID == rpID
        }
        return credentials.map { credential in
            var storedCredential = credential
            storedCredential.recordIdentifier = entryPath
            return storedCredential
        }
    }

    public func credential(
        withID credentialID: Data,
        relyingPartyID: String,
        recordIdentifier: String? = nil,
        requestPGPKeyPassphrase: @escaping (String) -> String
    ) throws -> PasskeyCredential {
        let paths: [String]
        if let recordIdentifier {
            paths = [recordIdentifier]
        } else {
            paths = try candidates(for: relyingPartyID).map(\.recordIdentifier)
        }
        for path in paths {
            let credentials = try credentials(
                inEntryWithPath: path,
                relyingPartyID: relyingPartyID,
                requestPGPKeyPassphrase: requestPGPKeyPassphrase
            )
            if let credential = credentials.first(where: { $0.credentialID == credentialID }) {
                return credential
            }
        }
        throw PasskeyError.credentialNotFound
    }

    /// Advances a nonzero authenticator counter before signing. Synced credentials
    /// use zero and remain counterless across devices.
    public func advanceSignatureCounter(
        for credential: PasskeyCredential,
        requestPGPKeyPassphrase: @escaping (String) -> String
    ) throws -> PasskeyCredential {
        guard credential.signCount > 0 else {
            return credential
        }
        guard credential.signCount < UInt32.max,
              let recordIdentifier = credential.recordIdentifier,
              let entity = passwordStore.fetchPasswordEntity(with: recordIdentifier),
              !entity.isDir else {
            throw PasskeyError.invalidCredential
        }

        let password = try passwordStore.decrypt(
            passwordEntity: entity,
            requestPGPKeyPassphrase: requestPGPKeyPassphrase
        )
        var lines = password.plainText.components(separatedBy: .newlines)
        guard let lineIndex = lines.firstIndex(where: { line in
            guard line.hasPrefix("passkey: "),
                  let data = line.dropFirst("passkey: ".count).data(using: .utf8),
                  let storedCredential = try? JSONDecoder().decode(PasskeyCredential.self, from: data) else {
                return false
            }
            return storedCredential.credentialID == credential.credentialID
        }) else {
            throw PasskeyError.credentialNotFound
        }

        var updatedCredential = credential
        updatedCredential.signCount += 1
        let replacementLine = "passkey: \(try updatedCredential.compactJSON())"
        lines[lineIndex] = replacementLine
        password.updatePassword(
            name: password.name,
            path: password.path,
            plainText: lines.joined(separator: "\n")
        )
        _ = try passwordStore.edit(passwordEntity: entity, password: password)
        return updatedCredential
    }

    public func remove(
        credentialID: Data,
        relyingPartyID: String,
        requestPGPKeyPassphrase: @escaping (String) -> String
    ) throws {
        let rpID = try PasskeyAuthenticator.normalizedRelyingPartyID(relyingPartyID)
        let entries = passwordStore.fetchPasswordEntityCoreData(withDir: false)
            .filter { $0.path.hasPrefix("\(Self.directoryName)/\(rpID)/") }

        for entity in entries {
            let password = try passwordStore.decrypt(
                passwordEntity: entity,
                requestPGPKeyPassphrase: requestPGPKeyPassphrase
            )
            let lines = password.plainText.components(separatedBy: .newlines)
            let matchingLines = lines.filter { line in
                guard line.hasPrefix("passkey: "),
                      let data = line.dropFirst("passkey: ".count).data(using: .utf8),
                      let credential = try? JSONDecoder().decode(PasskeyCredential.self, from: data) else {
                    return false
                }
                return credential.credentialID == credentialID
            }
            guard !matchingLines.isEmpty else {
                continue
            }

            let remainingLines = lines.filter { !matchingLines.contains($0) }
            let remainingText = remainingLines.joined(separator: "\n")
            let remainingCredentials = Self.credentials(in: remainingText)
            if remainingCredentials.isEmpty,
               remainingLines.allSatisfy({ $0.isEmpty || $0 == "passkey" }) {
                try passwordStore.delete(passwordEntity: entity)
            } else {
                password.updatePassword(
                    name: password.name,
                    path: password.path,
                    plainText: remainingText
                )
                _ = try passwordStore.edit(passwordEntity: entity, password: password)
            }
            return
        }

        throw PasskeyError.credentialNotFound
    }

    public static func entryPath(relyingPartyID: String, userName: String) -> String {
        let rpID = (try? PasskeyAuthenticator.normalizedRelyingPartyID(relyingPartyID)) ?? "invalid"
        let safeCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._@-".utf8)
        var slug = ""
        for byte in userName.utf8 {
            let component = safeCharacters.contains(byte) ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte)
            guard slug.utf8.count + component.utf8.count <= 140 else {
                break
            }
            slug += component
        }
        let safeSlug = (slug.isEmpty || slug == "." || slug == "..") ? "account" : slug
        let nameDigest = SHA256.hash(data: Data(userName.utf8))
            .prefix(9)
            .map { String(format: "%02x", $0) }
            .joined()
        return "\(directoryName)/\(rpID)/\(safeSlug)--\(nameDigest).gpg"
    }

    public static func accountName(forEntryPath entryPath: String) -> String {
        let fileName = (entryPath as NSString).lastPathComponent
        var accountName = (fileName as NSString).deletingPathExtension
        if accountName.count > 20,
           accountName[accountName.index(accountName.endIndex, offsetBy: -20)] == "-",
           accountName[accountName.index(accountName.endIndex, offsetBy: -19)] == "-",
           accountName.suffix(18).allSatisfy(\.isHexDigit) {
            accountName.removeLast(20)
        }
        return accountName.removingPercentEncoding ?? accountName
    }

    private static func credentials(in plainText: String) -> [PasskeyCredential] {
        plainText
            .components(separatedBy: .newlines)
            .compactMap { line in
                guard line.hasPrefix("passkey: "),
                      let data = line.dropFirst("passkey: ".count).data(using: .utf8) else {
                    return nil
                }
                return try? JSONDecoder().decode(PasskeyCredential.self, from: data)
            }
    }
}
