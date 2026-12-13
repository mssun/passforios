import CoreData
import XCTest

@testable import passKit
@testable import Pass

@MainActor
final class PasswordDetailModelTests: XCTestCase {
    private var controller: PersistenceController!

    override func setUp() {
        super.setUp()
        controller = PersistenceController.forUnitTests()
    }

    override func tearDown() {
        Defaults.isHideUnknownOn = false
        Defaults.isHideOTPOn = false
        controller = nil
        super.tearDown()
    }

    private func makeModel(plainText: String) -> PasswordDetailModel {
        let entity = PasswordEntity.insert(name: "site", path: "site.gpg", isDir: false, into: controller.viewContext())
        let model = PasswordDetailModel(entry: PasswordTableEntry(entity))
        model.setPassword(Password(name: "site", path: "site.gpg", plainText: plainText))
        return model
    }

    func testTOTPRemainingSecondsFromDate() {
        XCTAssertEqual(PasswordDetailModel.remainingSeconds(at: Date(timeIntervalSince1970: 0), period: 30), 30)
        XCTAssertEqual(PasswordDetailModel.remainingSeconds(at: Date(timeIntervalSince1970: 10), period: 30), 20)
        XCTAssertEqual(PasswordDetailModel.remainingSeconds(at: Date(timeIntervalSince1970: 59.5), period: 30), 0)
        XCTAssertEqual(PasswordDetailModel.remainingSeconds(at: Date(timeIntervalSince1970: 61), period: 60), 59)
    }

    func testOtpPeriodIsReadFromOtpauthAndSeparateField() {
        XCTAssertEqual(PasswordDetailModel.otpPeriod(in: "pw\notpauth://totp/a?secret=ABCD&period=60"), 60)
        XCTAssertEqual(PasswordDetailModel.otpPeriod(in: "pw\notp_period: 45"), 45)
        XCTAssertEqual(PasswordDetailModel.otpPeriod(in: "pw\nusername: me"), 30)
    }

    func testHOTPNextOnNonHOTPThrowsGetNextPasswordOfNonHotp() async {
        let model = makeModel(plainText: "secret\nusername: me")

        do {
            try await model.nextHOTP()
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? DetailError, .notHOTP)
            XCTAssertEqual(error.localizedDescription, "GetNextPasswordOfNonHotp.".localize())
        }
    }

    func testHiddenFieldCountMatchesPasswordParser() {
        let plainText = "secret\nfoo\notpauth://totp/a?secret=ABCD"
        let model = makeModel(plainText: plainText)
        let password = Password(name: "site", path: "site.gpg", plainText: plainText)

        Defaults.isHideUnknownOn = false
        Defaults.isHideOTPOn = false
        XCTAssertEqual(model.hiddenFieldCount, 0)

        Defaults.isHideUnknownOn = true
        Defaults.isHideOTPOn = true
        XCTAssertEqual(model.hiddenFieldCount, password.numberOfUnknowns + password.numberOfOtpRelated)
        XCTAssertGreaterThan(model.hiddenFieldCount, 0)
    }

    func testWebAddressAddsHttpsOnlyWhenSchemeIsMissing() {
        XCTAssertEqual(PasswordDetailModel.webAddress(from: "example.com"), "https://example.com")
        XCTAssertEqual(PasswordDetailModel.webAddress(from: "http://example.com"), "http://example.com")
        XCTAssertEqual(PasswordDetailModel.webAddress(from: "HTTPS://example.com"), "HTTPS://example.com")
    }
}
