import XCTest
@testable import passKit

final class PasskeyCredentialTest: XCTestCase {
    func testRegistrationCredentialUsesGopassJSONFieldsAndRoundTrips() throws {
        let registration = try PasskeyAuthenticator.createCredential(
            relyingPartyID: "Example.COM",
            userName: "alice@example.com",
            userDisplayName: "Alice",
            userHandle: Data("alice-id".utf8)
        )

        let json = try registration.credential.compactJSON()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["v"] as? Int, 1)
        XCTAssertEqual(object["rpId"] as? String, "example.com")
        XCTAssertEqual(object["userName"] as? String, "alice@example.com")
        XCTAssertEqual(object["userDisplayName"] as? String, "Alice")
        XCTAssertNotNil(object["credentialId"] as? String)
        XCTAssertNotNil(object["key"] as? String)
        XCTAssertEqual(object["coseAlg"] as? Int, -7)
        XCTAssertNil(object["recordIdentifier"])
        XCTAssertFalse((object["key"] as! String).contains("="))

        let decoded = try JSONDecoder().decode(PasskeyCredential.self, from: Data(json.utf8))
        XCTAssertEqual(decoded, registration.credential)
        XCTAssertEqual(registration.credential.relyingPartyID, "example.com")
        XCTAssertEqual(registration.credential.signCount, 0)
        XCTAssertTrue(registration.credential.backupEligible)
        XCTAssertTrue(registration.credential.backupState)
    }

    func testAssertionAuthenticatorDataSetsSyncedCredentialFlagsAndSignsHash() throws {
        let registration = try PasskeyAuthenticator.createCredential(
            relyingPartyID: "example.com",
            userName: "alice",
            userDisplayName: "Alice",
            userHandle: Data("alice-id".utf8)
        )
        let clientDataHash = Data(repeating: 0x42, count: 32)

        let assertion = try PasskeyAuthenticator.makeAssertion(
            for: registration.credential,
            clientDataHash: clientDataHash,
            userVerified: false
        )
        XCTAssertEqual(assertion.authenticatorData.count, 37)
        XCTAssertEqual(assertion.authenticatorData[32], 0x19) // UP, BE, and BS.
        XCTAssertEqual(Array(assertion.authenticatorData[33 ..< 37]), [0, 0, 0, 0])
        XCTAssertEqual(assertion.signature.first, 0x30) // ECDSA ASN.1 DER.

        let verifiedAssertion = try PasskeyAuthenticator.makeAssertion(
            for: registration.credential,
            clientDataHash: clientDataHash,
            userVerified: true
        )
        XCTAssertEqual(verifiedAssertion.authenticatorData[32], 0x1D) // UP, UV, BE, and BS.

        var countedCredential = registration.credential
        countedCredential.signCount = 5
        let countedAssertion = try PasskeyAuthenticator.makeAssertion(
            for: countedCredential,
            clientDataHash: clientDataHash,
            userVerified: false
        )
        XCTAssertEqual(Array(countedAssertion.authenticatorData[33 ..< 37]), [0, 0, 0, 5])
    }

    func testRegistrationAuthenticatorDataContainsAttestedCredential() throws {
        let registration = try PasskeyAuthenticator.createCredential(
            relyingPartyID: "example.com",
            userName: "alice",
            userDisplayName: "Alice",
            userHandle: Data("alice-id".utf8)
        )

        XCTAssertEqual(registration.attestationObject.first, 0xA3) // Three-item CBOR map.
        XCTAssertNotNil(registration.attestationObject.range(of: Data("none".utf8)))
        XCTAssertNotNil(registration.attestationObject.range(of: registration.credential.credentialID))
    }

    func testRelyingPartyIDRejectsPathComponents() {
        XCTAssertThrowsError(try PasskeyAuthenticator.normalizedRelyingPartyID("example.com/../other"))
    }

    func testAccountPathIsSafeAndReadable() {
        let path = PasskeyStore.entryPath(relyingPartyID: "example.com", userName: "alice/team@example.com")

        XCTAssertTrue(path.hasPrefix("passkeys/example.com/"))
        XCTAssertFalse(path.contains("alice/team"))
        XCTAssertEqual(PasskeyStore.accountName(forEntryPath: path), "alice/team@example.com")
    }
}
