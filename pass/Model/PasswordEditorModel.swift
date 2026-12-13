import passKit
import SwiftUI

enum EditorValidationError: Error, Equatable {
    case emptyName
    case leadingSlash
    case invalidName
    case cannotParseFilename

    var messageKey: String {
        switch self {
        case .emptyName: "FillInName."
        case .leadingSlash: "RemovePrefix."
        case .invalidName: "PasswordNameInvalid."
        case .cannotParseFilename: "CannotParseFilename."
        }
    }

    var message: String {
        messageKey.localize()
    }
}

@Observable @MainActor
final class PasswordEditorModel {
    enum Mode {
        case add
        case edit(PasswordEntity)
    }

    enum GenerateOutcome: Equatable {
        case generated
        case needsOverwriteConfirmation
    }

    let mode: Mode

    var name: String
    var folder: String
    var password: String
    var additions: String
    var generator: PasswordGenerator
    var showGeneratorSettings = false

    @ObservationIgnored private let original: Password?
    @ObservationIgnored private let passModel: PassModel

    init(mode: Mode, password original: Password? = nil, folder defaultFolder: String = "", passModel: PassModel? = nil) {
        self.mode = mode
        self.original = original
        self.passModel = passModel ?? .shared
        self.generator = Defaults.passwordGenerator
        self.password = original?.password ?? ""
        self.additions = original?.additionsPlainText ?? ""
        if let namePath = original?.namePath {
            let (folder, name) = Self.split(namePath: namePath)
            self.folder = folder
            self.name = name
        } else {
            self.folder = defaultFolder
            self.name = ""
        }
    }

    var isEditing: Bool {
        if case .edit = mode {
            return true
        }
        return false
    }

    var fullName: String {
        folder.isEmpty ? name : "\(folder)/\(name)"
    }

    var plainText: String {
        var text = password
        if !additions.isEmpty {
            text.append("\n")
            text.append(additions)
        }
        if !text.trimmingCharacters(in: .whitespaces).hasSuffix("\n") {
            text.append("\n")
        }
        return text
    }

    static func split(namePath: String) -> (folder: String, name: String) {
        guard let slash = namePath.lastIndex(of: "/") else {
            return ("", namePath)
        }
        return (String(namePath[..<slash]), String(namePath[namePath.index(after: slash)...]))
    }

    // MARK: - Validation

    func validate() -> EditorValidationError? {
        let fullName = fullName
        guard !fullName.isEmpty, !name.isEmpty else {
            return .emptyName
        }
        guard !fullName.hasPrefix("/") else {
            return .leadingSlash
        }
        guard let encoded = fullName.stringByAddingPercentEncodingForRFC3986(), var url = URL(string: encoded) else {
            return .invalidName
        }
        // Be consistent with PasswordStore.addPasswordEntities: every parent must shrink the path.
        var previousPathLength = Int.max
        while url.path != "." {
            url = url.deletingLastPathComponent()
            if url.path != ".", url.path.count >= previousPathLength {
                return .cannotParseFilename
            }
            previousPathLength = url.path.count
        }
        return nil
    }

    private func namePath() -> (name: String, path: String) {
        guard let encoded = fullName.stringByAddingPercentEncodingForRFC3986(), let url = URL(string: encoded) else {
            return ("", "")
        }
        return (url.lastPathComponent, url.appendingPathExtension("gpg").path)
    }

    // MARK: - Generator and OTP

    var passwordLineIsOTP: Bool {
        Constants.isOtpRelated(line: password)
    }

    var hasOTPConfiguration: Bool {
        additions.split(whereSeparator: \.isNewline).contains { Constants.isOtpRelated(line: String($0)) }
    }

    /// Replacing a first line that holds OTP settings destroys them, so the caller has to confirm first.
    func generate(overwriteOTP: Bool = false) -> GenerateOutcome {
        if passwordLineIsOTP, !overwriteOTP {
            return .needsOverwriteConfirmation
        }
        showGeneratorSettings = true
        password = generator.generate()
        return .generated
    }

    func persistGenerator() {
        Defaults.passwordGenerator = generator
    }

    func useGeneratedPassword(_ generated: String) {
        password = generated
    }

    /// Returns false when OTP settings already exist and `overwrite` was not granted.
    @discardableResult
    func applyOTP(from otpauth: String, overwrite: Bool = false) -> Bool {
        if hasOTPConfiguration {
            guard overwrite else {
                return false
            }
            additions = additions
                .split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !Constants.isOtpRelated(line: String($0)) }
                .joined(separator: "\n")
        }
        let existing = additions.trimmed
        additions = existing.isEmpty ? otpauth : existing + "\n" + otpauth
        return true
    }

    // MARK: - Saving

    @discardableResult
    func save(keyID: String? = nil) async throws -> PasswordEntity? {
        if let error = validate() {
            throw error
        }
        persistGenerator()
        let (name, path) = namePath()
        switch mode {
        case .add:
            return try await passModel.add(Password(name: name, path: path, plainText: plainText), keyID: keyID)
        case let .edit(entity):
            guard let original else {
                throw ModelError.passwordDoesNotExist
            }
            let editedText = plainText
            if original.plainText != editedText || original.path != path {
                original.updatePassword(name: name, path: path, plainText: editedText)
            }
            guard original.changed != 0 else {
                return entity
            }
            return try await passModel.edit(entity, with: original, keyID: keyID)
        }
    }

    func delete() throws {
        guard case let .edit(entity) = mode else {
            return
        }
        try passModel.store.delete(passwordEntity: entity)
    }
}
