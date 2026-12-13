import XCTest

@testable import passKit
@testable import Pass

@MainActor
final class KeyImportModelTests: XCTestCase {
    private final class Recorder: @unchecked Sendable {
        var keys: [String: String] = [:]
        var pgpSource: KeySource?
        var sshSource: KeySource?
        var finishError: Error?
    }

    private func makeEnvironment(_ recorder: Recorder, yubiKey: Bool = false) -> KeyImportEnvironment {
        let handler: KeyFileManager.KeyHandler = { value, key in recorder.keys[key] = value }
        return KeyImportEnvironment(
            publicPGP: KeyFileManager(keyType: PGPKey.PUBLIC, keyPath: "/dev/null", keyHandler: handler),
            privatePGP: KeyFileManager(keyType: PGPKey.PRIVATE, keyPath: "/dev/null", keyHandler: handler),
            privateSSH: KeyFileManager(keyType: SSHKey.PRIVATE, keyPath: "/dev/null", keyHandler: handler),
            isYubiKeyEnabled: { yubiKey },
            storedURL: { _ in nil },
            storeURLs: { _, _, _ in },
            beginPGPImport: { recorder.pgpSource = $0 },
            finishPGPImport: { if let error = recorder.finishError { throw error } },
            finishSSHImport: { recorder.sshSource = $0 }
        )
    }

    private func makeModel(_ kind: KeyKind, recorder: Recorder, yubiKey: Bool = false) -> KeyImportModel {
        KeyImportModel(kind: kind, environment: makeEnvironment(recorder, yubiKey: yubiKey), toasts: ToastCenter())
    }

    func testImportArmorStoresArmorSource() async throws {
        let recorder = Recorder()
        let model = makeModel(.pgp, recorder: recorder)
        model.source = .armor
        model.inputs[.pgpPublic]?.armorText = "public"
        model.inputs[.pgpPrivate]?.armorText = "private"

        try await model.importKey()

        XCTAssertEqual(recorder.pgpSource, .armor)
        XCTAssertEqual(recorder.keys[PGPKey.PUBLIC.getKeychainKey()], "public")
        XCTAssertEqual(recorder.keys[PGPKey.PRIVATE.getKeychainKey()], "private")
        XCTAssertNil(model.error)
    }

    func testImportURLInvalidProducesError() async {
        let recorder = Recorder()
        let model = makeModel(.pgp, recorder: recorder)
        model.source = .url
        model.inputs[.pgpPublic]?.urlText = "ftp://example.com/key"
        model.inputs[.pgpPrivate]?.urlText = "https://example.com/private"

        do {
            try await model.importKey()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(model.error, "UseEitherHttpsOrHttp.".localize())
        }
        XCTAssertNil(recorder.pgpSource)
    }

    func testMalformedArmorProducesError() async {
        let recorder = Recorder()
        let model = makeModel(.pgp, recorder: recorder)
        model.source = .armor
        model.inputs[.pgpPublic]?.armorText = "not a key \u{00E9}"
        model.inputs[.pgpPrivate]?.armorText = "private"

        do {
            try await model.importKey()
            XCTFail("non-ASCII armor must be rejected")
        } catch {
            XCTAssertNotNil(model.error)
        }

        // Text that is ASCII but not a key is caught when the agent loads the keys.
        recorder.finishError = AppError.keyImport
        model.inputs[.pgpPublic]?.armorText = "not a key"
        do {
            try await model.importKey()
            XCTFail("an unusable key must be rejected")
        } catch {
            XCTAssertNotNil(model.error)
        }
    }

    func testMalformedFileProducesError() throws {
        let recorder = Recorder()
        let model = makeModel(.pgp, recorder: recorder)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("invalid-\(UUID().uuidString).asc")
        try Data([0xFF, 0xFE, 0xFD, 0x80]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        model.pickFile(url, for: .pgpPublic)

        XCTAssertNotNil(model.error)
        XCTAssertNil(model.input(for: .pgpPublic).fileContent)
    }

    func testQRMapsToArmorSource() async throws {
        let recorder = Recorder()
        let model = makeModel(.sshPrivate, recorder: recorder)
        model.source = .qr
        model.beginScan(slot: .sshPrivate)
        _ = model.scan(segment: "-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----")
        model.finishScan()

        try await model.importKey()

        XCTAssertEqual(recorder.sshSource, .armor)
        XCTAssertNotNil(recorder.keys[SSHKey.PRIVATE.getKeychainKey()])
    }

    func testSSHKindDoesNotRequirePublicKey() async throws {
        let recorder = Recorder()
        let model = makeModel(.sshPrivate, recorder: recorder)
        model.source = .armor
        model.inputs[.sshPrivate]?.armorText = "key"

        XCTAssertEqual(model.slots, [.sshPrivate])
        try await model.importKey()
        XCTAssertNil(recorder.keys[PGPKey.PUBLIC.getKeychainKey()])
    }

    func testYubiKeyMakesPrivatePGPKeyOptional() async throws {
        let recorder = Recorder()
        let model = makeModel(.pgp, recorder: recorder, yubiKey: true)
        model.source = .armor
        model.inputs[.pgpPublic]?.armorText = "public"

        try await model.importKey()

        XCTAssertNil(recorder.keys[PGPKey.PRIVATE.getKeychainKey()])
    }
}
