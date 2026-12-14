//
//  PasskeyCredential.swift
//  passKit
//

import CryptoKit
import Foundation
import Security

/// A synced WebAuthn credential stored in the password store using the gopass
/// `passkey:` JSON format.
public struct PasskeyCredential: Codable, Equatable {
    public let version: Int
    public let relyingPartyID: String
    public let userName: String
    public let userDisplayName: String
    public let userHandle: Data
    public let credentialID: Data
    public let privateKey: Data
    public var signCount: UInt32
    public let backupEligible: Bool
    public let backupState: Bool
    public let coseAlgorithm: Int
    public var recordIdentifier: String?

    public var credentialIDBase64URL: String {
        credentialID.base64URLEncodedString()
    }

    public init(
        relyingPartyID: String,
        userName: String,
        userDisplayName: String,
        userHandle: Data,
        credentialID: Data,
        privateKey: Data,
        signCount: UInt32 = 0,
        backupEligible: Bool = true,
        backupState: Bool = true,
        coseAlgorithm: Int = -7
    ) {
        self.version = 1
        self.relyingPartyID = relyingPartyID
        self.userName = userName
        self.userDisplayName = userDisplayName
        self.userHandle = userHandle
        self.credentialID = credentialID
        self.privateKey = privateKey
        self.signCount = signCount
        self.backupEligible = backupEligible
        self.backupState = backupState
        self.coseAlgorithm = coseAlgorithm
        self.recordIdentifier = nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decode(Int.self, forKey: .version)
        self.relyingPartyID = try container.decode(String.self, forKey: .relyingPartyID)
        self.userName = try container.decode(String.self, forKey: .userName)
        self.userDisplayName = try container.decodeIfPresent(String.self, forKey: .userDisplayName) ?? userName
        self.userHandle = try Data(base64URL: container.decode(String.self, forKey: .userHandle))
        self.credentialID = try Data(base64URL: container.decode(String.self, forKey: .credentialID))
        self.privateKey = try Data(base64URL: container.decode(String.self, forKey: .privateKey))
        let count = try container.decodeIfPresent(UInt32.self, forKey: .signCount) ?? 0
        self.signCount = count
        self.backupEligible = try container.decodeIfPresent(Bool.self, forKey: .backupEligible) ?? false
        self.backupState = try container.decodeIfPresent(Bool.self, forKey: .backupState) ?? false
        self.coseAlgorithm = try container.decodeIfPresent(Int.self, forKey: .coseAlgorithm) ?? -7
        self.recordIdentifier = nil

        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(relyingPartyID, forKey: .relyingPartyID)
        try container.encode(userName, forKey: .userName)
        try container.encode(userDisplayName, forKey: .userDisplayName)
        try container.encode(userHandle.base64URLEncodedString(), forKey: .userHandle)
        try container.encode(credentialID.base64URLEncodedString(), forKey: .credentialID)
        try container.encode(privateKey.base64URLEncodedString(), forKey: .privateKey)
        try container.encode(signCount, forKey: .signCount)
        try container.encode(backupEligible, forKey: .backupEligible)
        try container.encode(backupState, forKey: .backupState)
        try container.encode(coseAlgorithm, forKey: .coseAlgorithm)
    }

    public func compactJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard let json = String(data: data, encoding: .utf8) else {
            throw PasskeyError.invalidCredential
        }
        return json
    }

    func validate() throws {
        guard version == 1,
              try PasskeyAuthenticator.normalizedRelyingPartyID(relyingPartyID) == relyingPartyID,
              !userHandle.isEmpty, userHandle.count <= 64,
              !credentialID.isEmpty, coseAlgorithm == -7,
              !backupState || backupEligible else {
            throw PasskeyError.invalidCredential
        }
        _ = try P256PrivateKeyCodec.decode(privateKey)
    }

    private enum CodingKeys: String, CodingKey {
        case version = "v"
        case relyingPartyID = "rpId"
        case userName
        case userDisplayName
        case userHandle
        case credentialID = "credentialId"
        case privateKey = "key"
        case signCount
        case backupEligible
        case backupState
        case coseAlgorithm = "coseAlg"
    }
}

public enum PasskeyError: Error {
    case invalidRelyingParty
    case invalidCredential
    case unsupportedAlgorithm
    case credentialNotFound
}

public enum PasskeyAuthenticator {
    private static let aaguid = Data([
        0x87, 0x76, 0x3D, 0x3E, 0xD8, 0x5F, 0x41, 0xD2,
        0x8C, 0x6F, 0xBD, 0x10, 0x70, 0x1E, 0xCC, 0x95,
    ])

    public static func createCredential(
        relyingPartyID: String,
        userName: String,
        userDisplayName: String,
        userHandle: Data,
        userVerified: Bool = false
    ) throws -> (credential: PasskeyCredential, attestationObject: Data) {
        let rpID = try normalizedRelyingPartyID(relyingPartyID)
        guard !userHandle.isEmpty, userHandle.count <= 64 else {
            throw PasskeyError.invalidCredential
        }

        let privateKey = P256.Signing.PrivateKey()
        let credentialID = try randomCredentialID()

        let cosePublicKey = try COSEKey.ec2(privateKey.publicKey.x963Representation)
        let authenticatorData = makeAuthenticatorData(
            relyingPartyID: rpID,
            flags: 0x01 | 0x08 | 0x10 | 0x40 | (userVerified ? 0x04 : 0),
            signCount: 0,
            attestedCredentialData: aaguid + UInt16(credentialID.count).bigEndianData + credentialID + cosePublicKey
        )
        let attestationObject = CBOR.map([
            (CBOR.text("fmt"), CBOR.text("none")),
            (CBOR.text("attStmt"), CBOR.map([])),
            (CBOR.text("authData"), CBOR.byteString(authenticatorData)),
        ])

        let credential = PasskeyCredential(
            relyingPartyID: rpID,
            userName: userName,
            userDisplayName: userDisplayName,
            userHandle: userHandle,
            credentialID: credentialID,
            privateKey: P256PrivateKeyCodec.encode(privateKey),
            signCount: 0,
            backupEligible: true,
            backupState: true,
            coseAlgorithm: -7
        )
        return (credential, attestationObject)
    }

    private static func randomCredentialID() throws -> Data {
        var credentialID = Data(count: 32)
        let status = credentialID.withUnsafeMutableBytes { bytes in
            SecRandomCopyBytes(kSecRandomDefault, bytes.count, bytes.baseAddress!)
        }
        guard status == errSecSuccess else {
            throw PasskeyError.invalidCredential
        }
        return credentialID
    }

    public static func makeAssertion(
        for credential: PasskeyCredential,
        clientDataHash: Data,
        userVerified: Bool
    ) throws -> (authenticatorData: Data, signature: Data) {
        guard clientDataHash.count == 32 else {
            throw PasskeyError.invalidCredential
        }
        try credential.validate()

        let privateKey = try P256PrivateKeyCodec.decode(credential.privateKey)
        var flags: UInt8 = 0x01 // UP.
        if credential.backupEligible {
            flags |= 0x08
        }
        if credential.backupState {
            flags |= 0x10
        }
        if userVerified {
            flags |= 0x04
        }
        let authenticatorData = makeAuthenticatorData(
            relyingPartyID: credential.relyingPartyID,
            flags: flags,
            signCount: credential.signCount
        )
        let signature = try privateKey.signature(for: authenticatorData + clientDataHash).derRepresentation
        return (authenticatorData, signature)
    }

    public static func normalizedRelyingPartyID(_ relyingPartyID: String) throws -> String {
        let value = relyingPartyID.lowercased()
        guard !value.isEmpty,
              value.utf8.count <= 253,
              value.range(of: "^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$", options: .regularExpression) != nil,
              !value.contains(".."),
              value.split(separator: ".").allSatisfy({
                  $0.utf8.count <= 63 && !$0.isEmpty && !$0.hasPrefix("-") && !$0.hasSuffix("-")
              }) else {
            throw PasskeyError.invalidRelyingParty
        }
        return value
    }

    private static func makeAuthenticatorData(
        relyingPartyID: String,
        flags: UInt8,
        signCount: UInt32,
        attestedCredentialData: Data = Data()
    ) -> Data {
        var result = Data(SHA256.hash(data: Data(relyingPartyID.utf8)))
        result.append(flags)
        result.append(signCount.bigEndianData)
        result.append(attestedCredentialData)
        return result
    }
}

private enum COSEKey {
    static func ec2(_ x963PublicKey: Data) throws -> Data {
        guard x963PublicKey.count == 65, x963PublicKey.first == 0x04 else {
            throw PasskeyError.invalidCredential
        }
        return CBOR.map([
            (CBOR.unsigned(1), CBOR.unsigned(2)),
            (CBOR.unsigned(3), CBOR.negative(-7)),
            (CBOR.negative(-1), CBOR.unsigned(1)),
            (CBOR.negative(-2), CBOR.byteString(x963PublicKey.subdata(in: 1 ..< 33))),
            (CBOR.negative(-3), CBOR.byteString(x963PublicKey.subdata(in: 33 ..< 65))),
        ])
    }
}

private enum CBOR {
    static func unsigned(_ value: UInt64) -> Data {
        encode(value, majorType: 0)
    }

    static func negative(_ value: Int64) -> Data {
        precondition(value < 0)
        return encode(UInt64(-1 - value), majorType: 1)
    }

    static func byteString(_ data: Data) -> Data {
        encode(Data(data), majorType: 2)
    }

    static func text(_ string: String) -> Data {
        encode(Data(string.utf8), majorType: 3)
    }

    static func map(_ values: [(Data, Data)]) -> Data {
        var result = encode(UInt64(values.count), majorType: 5)
        for (key, value) in values {
            result.append(key)
            result.append(value)
        }
        return result
    }

    private static func encode(_ data: Data, majorType: UInt8) -> Data {
        var result = encode(UInt64(data.count), majorType: majorType)
        result.append(data)
        return result
    }

    private static func encode(_ value: UInt64, majorType: UInt8) -> Data {
        let prefix = majorType << 5
        switch value {
        case 0 ..< 24:
            return Data([prefix | UInt8(value)])
        case 24 ..< 256:
            return Data([prefix | 24, UInt8(value)])
        case 256 ..< 65536:
            var result = Data([prefix | 25])
            result.append(UInt16(value).bigEndianData)
            return result
        case 65536 ..< 4_294_967_296:
            var result = Data([prefix | 26])
            result.append(UInt32(value).bigEndianData)
            return result
        default:
            var result = Data([prefix | 27])
            result.append(value.bigEndianData)
            return result
        }
    }
}

private enum P256PrivateKeyCodec {
    private static let ecPublicKeyOID = Data([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01])
    private static let prime256v1OID = Data([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07])

    static func encode(_ privateKey: P256.Signing.PrivateKey) -> Data {
        let publicKey = privateKey.publicKey.x963Representation
        let ecPrivateKey = sequence([
            integer(1),
            octetString(privateKey.rawRepresentation),
            tagged(0xA0, oid(prime256v1OID)),
            tagged(0xA1, bitString(publicKey)),
        ])
        let algorithm = sequence([oid(ecPublicKeyOID), oid(prime256v1OID)])
        return sequence([integer(0), algorithm, octetString(ecPrivateKey)])
    }

    static func decode(_ data: Data) throws -> P256.Signing.PrivateKey {
        let components = try decodeECPrivateKey(privateKeyOctets(from: data))
        let key = try P256.Signing.PrivateKey(rawRepresentation: components.scalar)
        if let encodedPublicKey = components.publicKey,
           encodedPublicKey != key.publicKey.x963Representation {
            throw PasskeyError.invalidCredential
        }
        return key
    }

    private static func privateKeyOctets(from data: Data) throws -> Data {
        var root = DERReader(data)
        var privateKeyInfo = try DERReader(root.read(tag: 0x30))
        guard root.isAtEnd,
              try privateKeyInfo.readInteger() == 0 else {
            throw PasskeyError.invalidCredential
        }
        var algorithm = try DERReader(privateKeyInfo.read(tag: 0x30))
        guard try algorithm.read(tag: 0x06) == ecPublicKeyOID,
              try algorithm.read(tag: 0x06) == prime256v1OID,
              algorithm.isAtEnd else {
            throw PasskeyError.unsupportedAlgorithm
        }
        let ecPrivateKey = try privateKeyInfo.read(tag: 0x04)
        guard privateKeyInfo.isAtEnd else {
            throw PasskeyError.invalidCredential
        }
        return ecPrivateKey
    }

    private static func decodeECPrivateKey(_ data: Data) throws -> (scalar: Data, publicKey: Data?) {
        var ecPrivateKey = DERReader(data)
        var ecSequence = try DERReader(ecPrivateKey.read(tag: 0x30))
        guard ecPrivateKey.isAtEnd,
              try ecSequence.readInteger() == 1 else {
            throw PasskeyError.invalidCredential
        }
        let scalar = try ecSequence.read(tag: 0x04)
        guard scalar.count == 32 else {
            throw PasskeyError.invalidCredential
        }
        var encodedPublicKey: Data?
        while !ecSequence.isAtEnd {
            let (tag, value) = try ecSequence.readAny()
            switch tag {
            case 0xA0:
                var parameters = DERReader(value)
                guard try parameters.read(tag: 0x06) == prime256v1OID, parameters.isAtEnd else {
                    throw PasskeyError.unsupportedAlgorithm
                }
            case 0xA1:
                var publicKey = DERReader(value)
                let bitString = try publicKey.read(tag: 0x03)
                guard publicKey.isAtEnd, bitString.first == 0, bitString.count == 66 else {
                    throw PasskeyError.invalidCredential
                }
                encodedPublicKey = bitString.dropFirst()
            default:
                throw PasskeyError.invalidCredential
            }
        }
        return (scalar, encodedPublicKey)
    }

    private static func sequence(_ values: [Data]) -> Data {
        tagged(0x30, values.reduce(into: Data()) { $0.append($1) })
    }

    private static func integer(_ value: UInt8) -> Data {
        tagged(0x02, Data([value]))
    }

    private static func oid(_ value: Data) -> Data {
        tagged(0x06, value)
    }

    private static func octetString(_ value: Data) -> Data {
        tagged(0x04, value)
    }

    private static func bitString(_ value: Data) -> Data {
        tagged(0x03, Data([0]) + value)
    }

    private static func tagged(_ tag: UInt8, _ content: Data) -> Data {
        var result = Data([tag])
        result.append(length(content.count))
        result.append(content)
        return result
    }

    private static func length(_ value: Int) -> Data {
        if value < 128 {
            return Data([UInt8(value)])
        }
        let allBytes = withUnsafeBytes(of: UInt64(value).bigEndian, Array.init)
        let bytes = allBytes.drop(while: { $0 == 0 })
        return Data([0x80 | UInt8(bytes.count)]) + Data(bytes)
    }
}

private struct DERReader {
    private let data: Data
    private var offset = 0

    init(_ data: Data) {
        self.data = data
    }

    var isAtEnd: Bool {
        offset == data.count
    }

    mutating func read(tag expectedTag: UInt8) throws -> Data {
        let (tag, value) = try readAny()
        guard tag == expectedTag else {
            throw PasskeyError.invalidCredential
        }
        return value
    }

    mutating func readInteger() throws -> Int {
        let value = try read(tag: 0x02)
        guard value.count == 1 else {
            throw PasskeyError.invalidCredential
        }
        return Int(value[0])
    }

    mutating func readAny() throws -> (UInt8, Data) {
        guard offset < data.count else {
            throw PasskeyError.invalidCredential
        }
        let tag = data[offset]
        offset += 1
        guard offset < data.count else {
            throw PasskeyError.invalidCredential
        }
        let firstLength = data[offset]
        offset += 1
        let length: Int
        if firstLength & 0x80 == 0 {
            length = Int(firstLength)
        } else {
            let lengthBytesCount = Int(firstLength & 0x7F)
            guard lengthBytesCount > 0, lengthBytesCount <= MemoryLayout<Int>.size,
                  offset + lengthBytesCount <= data.count else {
                throw PasskeyError.invalidCredential
            }
            var parsedLength = 0
            for byte in data[offset ..< offset + lengthBytesCount] {
                guard parsedLength <= (Int.max - Int(byte)) / 256 else {
                    throw PasskeyError.invalidCredential
                }
                parsedLength = parsedLength * 256 + Int(byte)
            }
            length = parsedLength
            offset += lengthBytesCount
        }
        guard length >= 0, length <= data.count - offset else {
            throw PasskeyError.invalidCredential
        }
        let value = data.subdata(in: offset ..< offset + length)
        offset += length
        return (tag, value)
    }
}

private extension Data {
    init(base64URL value: String) throws {
        var base64 = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padding = (4 - base64.count % 4) % 4
        base64 += String(repeating: "=", count: padding)
        guard let decoded = Data(base64Encoded: base64) else {
            throw PasskeyError.invalidCredential
        }
        self = decoded
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private extension UInt16 {
    var bigEndianData: Data {
        withUnsafeBytes(of: bigEndian) { Data($0) }
    }
}

private extension UInt32 {
    var bigEndianData: Data {
        withUnsafeBytes(of: bigEndian) { Data($0) }
    }
}

private extension UInt64 {
    var bigEndianData: Data {
        withUnsafeBytes(of: bigEndian) { Data($0) }
    }
}
