import XCTest

@testable import passKit
@testable import Pass

@MainActor
final class PasswordEditorModelTests: XCTestCase {
    private func makeModel(name: String = "site", folder: String = "") -> PasswordEditorModel {
        let model = PasswordEditorModel(mode: .add, folder: folder)
        model.name = name
        return model
    }

    func testValidateAcceptsPlainAndNestedNames() {
        XCTAssertNil(makeModel().validate())
        XCTAssertNil(makeModel(name: "github", folder: "work/dev").validate())
    }

    func testValidateRejectsEmptyName() {
        let error = makeModel(name: "").validate()

        XCTAssertEqual(error, .emptyName)
        XCTAssertEqual(error?.messageKey, "FillInName.")
    }

    func testValidateRejectsEmptyNameInsideFolder() {
        XCTAssertEqual(makeModel(name: "", folder: "work").validate(), .emptyName)
    }

    func testValidateRejectsLeadingSlash() {
        let error = makeModel(name: "/site").validate()

        XCTAssertEqual(error, .leadingSlash)
        XCTAssertEqual(error?.messageKey, "RemovePrefix.")
    }

    func testValidateRejectsLeadingSlashInFolder() {
        XCTAssertEqual(makeModel(name: "site", folder: "/work").validate(), .leadingSlash)
    }

    func testValidateAcceptsUnicodeAndLeadingDot() {
        XCTAssertNil(makeModel(name: "微信 🔑").validate())
        XCTAssertNil(makeModel(name: ".hidden").validate())
    }

    func testOTPOverwriteFlag() {
        let model = makeModel()
        model.password = "otpauth://totp/a?secret=ABCD"

        XCTAssertTrue(model.passwordLineIsOTP)
        XCTAssertEqual(model.generate(), .needsOverwriteConfirmation)
        XCTAssertEqual(model.password, "otpauth://totp/a?secret=ABCD")
        XCTAssertEqual(model.generate(overwriteOTP: true), .generated)
        XCTAssertFalse(model.passwordLineIsOTP)
    }

    func testApplyOTPAsksBeforeReplacingExistingConfiguration() {
        let model = makeModel()
        model.additions = "username: me\notpauth://totp/old?secret=AAAA"

        XCTAssertFalse(model.applyOTP(from: "otpauth://totp/new?secret=BBBB"))
        XCTAssertTrue(model.additions.contains("old"))

        XCTAssertTrue(model.applyOTP(from: "otpauth://totp/new?secret=BBBB", overwrite: true))
        XCTAssertFalse(model.additions.contains("old"))
        XCTAssertTrue(model.additions.contains("new"))
        XCTAssertTrue(model.additions.contains("username: me"))
    }

    func testApplyOTPAppendsToEmptyAdditions() {
        let model = makeModel()

        XCTAssertTrue(model.applyOTP(from: "otpauth://totp/new?secret=BBBB"))
        XCTAssertEqual(model.additions, "otpauth://totp/new?secret=BBBB")
    }

    func testPlainTextEndsWithNewline() {
        let model = makeModel()
        model.password = "secret"
        model.additions = "username: me"

        XCTAssertEqual(model.plainText, "secret\nusername: me\n")
    }

    func testEditModeSplitsExistingPathIntoFolderAndName() {
        let password = Password(name: "github", path: "work/dev/github.gpg", plainText: "pw\nusername: me")
        let entity = PasswordEntity(context: PersistenceController.forUnitTests().viewContext())
        let model = PasswordEditorModel(mode: .edit(entity), password: password)

        XCTAssertEqual(model.folder, "work/dev")
        XCTAssertEqual(model.name, "github")
        XCTAssertEqual(model.password, "pw")
        XCTAssertEqual(model.additions, "username: me")
        XCTAssertTrue(model.isEditing)
    }
}
