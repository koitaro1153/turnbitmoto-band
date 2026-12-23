// Derived from BlueBand Map (f470c620).
// Copyright 2026 LordierClaw. SPDX-License-Identifier: Apache-2.0
// TurnBitMoto runs the upstream synthetic fixtures against TurnBitMotoBand and CommonCrypto.

import Foundation
import XCTest
import TurnBitMotoBand

final class SessionCryptoTests: XCTestCase {
    private let aes = CommonCryptoAESBlockCipher()
    func testHMACMatchesRFC4231CaseOne() {
        let digest = SessionCrypto.hmacSHA256(
            message: Data("Hi There".utf8),
            key: Data(repeating: 0x0B, count: 20)
        )

        XCTAssertEqual(digest, Data(testHex: """
            b0344c61 d8db3853 5ca8afce af0bf12b
            881dc200 c9833da7 26e9376c 2e32cff7
            """))
    }

    func testHKDFExpandMatchesRFC5869CaseOne() throws {
        let prk = Data(testHex: """
            07770936 2c2e32df 0ddc3f0d c47bba63
            90b6c73b b50f9c31 22ec844a d7c2b3e5
            """)
        let info = Data(testHex: "f0f1f2f3f4f5f6f7f8f9")

        let output = try SessionCrypto.hkdfExpand(prk: prk, info: info, outputLength: 42)

        XCTAssertEqual(output, Data(testHex: """
            3cb25f25 faacd57a 90434f64 d0362f2a
            2d2d0a90 cf1a5a4c 5db02d56 ecc4c5bf
            34007208d5b887185865
            """))
    }

    func testSyntheticXiaomiDerivationUsesNonceAsHMACKey() throws {
        let authKey = try AuthKey(bytes: Data((0x00..<0x10).map(UInt8.init)))
        let phone = Data((0x20..<0x30).map(UInt8.init))
        let watch = Data((0x30..<0x40).map(UInt8.init))

        let keys = try SessionCrypto.derive(authKey: authKey, phoneNonce: phone, watchNonce: watch)

        XCTAssertEqual(keys.decryptKey, Data(testHex: "e58c7a55 b44ceba4 d831383e 2e284c08"))
        XCTAssertEqual(keys.encryptKey, Data(testHex: "7a05cade 77011d75 292b2889 496a71b2"))
        XCTAssertEqual(keys.decryptNonce, Data(testHex: "85ba506d"))
        XCTAssertEqual(keys.encryptNonce, Data(testHex: "d77bae53"))
    }

    func testWatchHMACUsesDecryptKeyAndConstantLengthProof() throws {
        let authKey = try AuthKey(bytes: Data((0x00..<0x10).map(UInt8.init)))
        let phone = Data((0x20..<0x30).map(UInt8.init))
        let watch = Data((0x30..<0x40).map(UInt8.init))
        let keys = try SessionCrypto.derive(authKey: authKey, phoneNonce: phone, watchNonce: watch)
        let expected = Data(testHex: "5ed55688 fdf9a337 95cde8d0 61d29ef5 61b2cc15 a74ccf07 21330afc 7315cbe2")

        XCTAssertTrue(SessionCrypto.verifyWatchHMAC(expected, keys: keys, phoneNonce: phone, watchNonce: watch))
        XCTAssertFalse(SessionCrypto.verifyWatchHMAC(Data(repeating: 0, count: 32), keys: keys,
                                                     phoneNonce: phone, watchNonce: watch))
        XCTAssertFalse(SessionCrypto.verifyWatchHMAC(Data(), keys: keys,
                                                     phoneNonce: phone, watchNonce: watch))
    }

    func testCTRMatchesNISTSP80038AFiveOne() throws {
        #if !os(Linux)
        let key = Data(testHex: "2b7e1516 28aed2a6 abf71588 09cf4f3c")
        let counter = Data(testHex: "f0f1f2f3 f4f5f6f7 f8f9fafb fcfdfeff")
        let plaintext = Data(testHex: """
            6bc1bee2 2e409f96 e93d7e11 7393172a
            ae2d8a57 1e03ac9c 9eb76fac 45af8e51
            """)

        let ciphertext = try SessionCrypto.cryptCTR(plaintext, key: key, initialCounter: counter, cipher: aes)

        XCTAssertEqual(ciphertext, Data(testHex: """
            874d6191 b620e326 1bef6864 990db6ce
            9806f66b 7970fdff 8617187b b9fffdff
            """))
        #else
        throw XCTSkip("Apple CommonCrypto is required")
        #endif
    }

    func testXiaomiCTRAppliesSameTransformTwice() throws {
        #if !os(Linux)
        let key = Data(testHex: "00112233 44556677 8899aabb ccddeeff")
        let plaintext = Data("partial protobuf payload".utf8)

        let ciphertext = try SessionCrypto.cryptCTR(plaintext, key: key, cipher: aes)
        let restored = try SessionCrypto.cryptCTR(ciphertext, key: key, cipher: aes)

        XCTAssertNotEqual(ciphertext, plaintext)
        XCTAssertEqual(restored, plaintext)
        #else
        throw XCTSkip("Apple CommonCrypto is required")
        #endif
    }

    func testCCMMatchesIndependentAESCCMVectorWithoutAAD() throws {
        #if !os(Linux)
        let key = Data((0x00..<0x10).map(UInt8.init))
        let nonce = Data((0xA0..<0xAC).map(UInt8.init))
        let plaintext = Data((0x01..<0x22).map(UInt8.init))

        let encrypted = try SessionCrypto.encryptCCM(plaintext, key: key, nonce: nonce, tagLength: 4, cipher: aes)

        XCTAssertEqual(encrypted, Data(testHex: """
            afb16bd5 a039cd89 dbcc0bf1 973ed6f3
            5ae53cdd a49dcd18 96cd2b10 b832f7e5
            0d7b7acba2
            """))
        #else
        throw XCTSkip("Apple CommonCrypto is required")
        #endif
    }

    func testRejectsInvalidCryptoDimensions() {
        XCTAssertThrowsError(try SessionCrypto.cryptCTR(Data([1]), key: Data(count: 15), cipher: aes))
        XCTAssertThrowsError(try SessionCrypto.cryptCTR(Data([1]), key: Data(count: 16),
                                                        initialCounter: Data(count: 15), cipher: aes))
        XCTAssertThrowsError(try SessionCrypto.encryptCCM(Data(), key: Data(count: 16),
                                                          nonce: Data(count: 11), cipher: aes))
        XCTAssertThrowsError(try SessionCrypto.encryptCCM(Data(), key: Data(count: 16),
                                                          nonce: Data(count: 12), tagLength: 3, cipher: aes))
        XCTAssertThrowsError(try SessionCrypto.hkdfExpand(prk: Data([1]), info: Data(),
                                                          outputLength: 8_161))
    }
}

final class ThirdPartyAppCodecTests: XCTestCase {
    private let identity = ThirdPartyAppIdentity(
        packageName: "demo",
        fingerprint: Data([0x01, 0x02, 0x03, 0x04])
    )

    func testDecodesStatusRequestWithPackageAndFingerprint() throws {
        let command = try BandCommand.decode(
            Data(testHex: "08141006 b2010e2a 0c0a0464 656d6f12 04010203 04")
        )

        XCTAssertEqual(try ThirdPartyAppCodec.decode(command), .statusRequest(identity))
    }

    func testDecodesWearMessageWithOpaqueContent() throws {
        let command = try BandCommand.decode(
            Data(testHex: "08141009 b201164a 140a0c0a 0464656d 6f120401 02030412 0450494e 47")
        )

        XCTAssertEqual(
            try ThirdPartyAppCodec.decode(command),
            .wearMessage(identity: identity, content: Data("PING".utf8))
        )
    }

    func testEncodesConnectedStatusExactly() {
        XCTAssertEqual(
            ThirdPartyAppCodec.status(identity: identity, connected: true).encode(),
            Data(testHex: "08141007 b2011242 100a0c0a 0464656d 6f120401 02030410 01")
        )
    }

    func testEncodesPhoneMessageExactly() {
        XCTAssertEqual(
            ThirdPartyAppCodec.phoneMessage(identity: identity, content: Data("PING".utf8)).encode(),
            Data(testHex: "08141008 b201164a 140a0c0a 0464656d 6f120401 02030412 0450494e 47")
        )
    }

    func testRejectsWrongTypeAndMalformedIdentity() throws {
        XCTAssertThrowsError(
            try ThirdPartyAppCodec.decode(BandCommand(type: 2, subtype: 6, bodyField: 22, body: Data()))
        )
        let emptyFingerprint = try BandCommand.decode(
            Data(testHex: "08141006 b2010a2a 080a0464 656d6f12 00")
        )
        XCTAssertThrowsError(try ThirdPartyAppCodec.decode(emptyFingerprint))
    }
}

extension Data {
    init(testHex: String) {
        let compact = testHex.filter { !$0.isWhitespace }
        precondition(compact.count.isMultiple(of: 2))
        var output = Data(capacity: compact.count / 2)
        var index = compact.startIndex
        while index < compact.endIndex {
            let next = compact.index(index, offsetBy: 2)
            output.append(UInt8(compact[index..<next], radix: 16)!)
            index = next
        }
        self = output
    }
}

final class BandAuthKeyImportTests: XCTestCase {
    func testAcceptsASCIIPairsAndRejectsNonASCIIAndSignedPairs() throws {
        let hex = String(repeating: "aB", count: 16)
        let expected = Data(repeating: 0xAB, count: 16)
        XCTAssertEqual(try AuthKey(hex: "\n" + hex + " \n").bytes, expected)
        XCTAssertThrowsError(try AuthKey(hex: "+b" + String(hex.dropFirst(2))))
        XCTAssertThrowsError(try AuthKey(hex: String(repeating: "é", count: 16)))
    }
}
