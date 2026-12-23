// Derived from BlueBand Map (f470c620).
// Copyright 2026 LordierClaw. SPDX-License-Identifier: Apache-2.0
// TurnBitMoto runs the upstream synthetic fixtures against TurnBitMotoBand and CommonCrypto.

import Foundation
import XCTest
import TurnBitMotoBand

final class BandAuthenticatorTranscriptTests: XCTestCase {
    private let authKey = try! AuthKey(bytes: Data(0x00..<0x10))
    private let phoneNonce = Data((0x20..<0x30).map(UInt8.init))
    private let watchNonce = Data((0x30..<0x40).map(UInt8.init))

    func testSuccessfulTranscriptReturnsKeysAndSendsTwoSteps() async throws {
        #if !os(Linux)
        let keys = try SessionCrypto.derive(authKey: authKey, phoneNonce: phoneNonce, watchNonce: watchNonce)
        let watchHMAC = SessionCrypto.hmacSHA256(message: watchNonce + phoneNonce, key: keys.decryptKey)
        let transport = ScriptedAuthTransport(responsesBySend: [
            [watchNonceMessage(hmac: watchHMAC)],
            [BandTransportMessage(channel: 1, opcode: 1, body: Data([0x08, 0x01, 0x10, 0x1B]))]
        ])
        let result = try await subject().authenticate(authKey: authKey, transport: transport)
        let sentCount = await transport.sentMessages.count
        XCTAssertEqual(result.keys, keys)
        XCTAssertEqual(sentCount, 2)
        #else
        throw XCTSkip("Apple CommonCrypto is required")
        #endif
    }

    func testInvalidWatchHMACClosesTransport() async {
        let transport = ScriptedAuthTransport(responsesBySend: [
            [watchNonceMessage(hmac: Data(repeating: 0, count: 32))]
        ])
        do {
            _ = try await subject().authenticate(authKey: authKey, transport: transport)
            XCTFail("Expected mismatch")
        } catch {
            XCTAssertEqual(error as? BandAuthenticationError, .hmacMismatch)
        }
        let closed = await transport.isClosed
        XCTAssertTrue(closed)
    }

    func testTimeoutClosesTransport() async {
        let transport = ScriptedAuthTransport(responsesBySend: [])
        let subject = BandAuthenticator(
            timeout: .milliseconds(5),
            nonceGenerator: { [phoneNonce] in phoneNonce },
            device: fixedDevice,
            cipher: CommonCryptoAESBlockCipher()
        )
        do {
            _ = try await subject.authenticate(authKey: authKey, transport: transport)
            XCTFail("Expected timeout")
        } catch {
            XCTAssertEqual(error as? BandAuthenticationError, .timeout)
        }
        let closed = await transport.isClosed
        XCTAssertTrue(closed)
    }

    func testTimeoutReleasesPendingSPPConfiguration() async {
        let transport = ScriptedAuthTransport(responsesBySend: [], stallsConfiguration: true)
        let authenticator = BandAuthenticator(timeout: .milliseconds(20), cipher: CommonCryptoAESBlockCipher())
        do {
            _ = try await authenticator.authenticate(authKey: authKey, transport: transport)
            XCTFail("Expected timeout")
        } catch {
            XCTAssertEqual(error as? BandAuthenticationError, .timeout)
        }
        let closed = await transport.isClosed
        XCTAssertTrue(closed)
    }

    private var fixedDevice: AuthDeviceDescriptor {
        AuthDeviceDescriptor(apiLevel: 17, phoneName: "Fixture", region: "US")
    }

    private func subject() -> BandAuthenticator {
        BandAuthenticator(
            timeout: .seconds(1),
            nonceGenerator: { [phoneNonce] in phoneNonce },
            device: fixedDevice,
            cipher: CommonCryptoAESBlockCipher()
        )
    }

    private func watchNonceMessage(hmac: Data) -> BandTransportMessage {
        let authBody = Data([0xFA, 0x01, 0x34, 0x0A, 0x10]) + watchNonce + Data([0x12, 0x20]) + hmac
        return BandTransportMessage(
            channel: 1,
            opcode: 1,
            body: BandCommand(type: 1, subtype: 26, bodyField: 3, body: authBody).encode()
        )
    }
}


private actor ScriptedAuthTransport: BandTransportProtocol {
    private let stream: AsyncThrowingStream<BandTransportMessage, Error>
    private let continuation: AsyncThrowingStream<BandTransportMessage, Error>.Continuation
    private var responsesBySend: [[BandTransportMessage]]
    private let stallsConfiguration: Bool
    private var configuration: CheckedContinuation<Void, Error>?
    private(set) var sentMessages: [BandTransportMessage] = []
    private(set) var isClosed = false

    init(responsesBySend: [[BandTransportMessage]], stallsConfiguration: Bool = false) {
        self.responsesBySend = responsesBySend
        self.stallsConfiguration = stallsConfiguration
        var continuation: AsyncThrowingStream<BandTransportMessage, Error>.Continuation!
        stream = AsyncThrowingStream { continuation = $0 }
        self.continuation = continuation
    }

    func configure() async throws {
        guard !isClosed else { throw BandAuthenticationError.disconnected }
        if stallsConfiguration {
            try await withCheckedThrowingContinuation { configuration = $0 }
        }
    }
    func send(channel: UInt8, opcode: UInt8, body: Data) async throws {
        sentMessages.append(BandTransportMessage(channel: channel, opcode: opcode, body: body))
        if !responsesBySend.isEmpty { responsesBySend.removeFirst().forEach { continuation.yield($0) } }
    }
    func incoming() async -> AsyncThrowingStream<BandTransportMessage, Error> { stream }
    func close() async {
        isClosed = true
        configuration?.resume(throwing: BandAuthenticationError.disconnected)
        configuration = nil
        continuation.finish()
    }
}
