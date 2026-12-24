// Derived from BlueBand Map (f470c620).
// Copyright 2026 LordierClaw. SPDX-License-Identifier: Apache-2.0
// Adapted for the TurnBitMoto app module.

import Foundation

public struct ThirdPartyAppIdentity: Equatable, Sendable {
    public let packageName: String
    public let fingerprint: Data

    public init(packageName: String, fingerprint: Data) {
        self.packageName = packageName
        self.fingerprint = fingerprint
    }
}

public enum ThirdPartyAppPacket: Equatable, Sendable {
    case statusRequest(ThirdPartyAppIdentity)
    case wearMessage(identity: ThirdPartyAppIdentity, content: Data)
    /// 20/0 の返事: バンドに入っているアプリ（パッケージ名と指紋）
    case appList([ThirdPartyAppIdentity])
}

public enum ThirdPartyAppCodec {
    public enum Error: Swift.Error, Equatable {
        case unexpectedCommand
        case missingField
        case invalidPackage
        case invalidFingerprint
    }

    public static func decode(_ command: BandCommand) throws -> ThirdPartyAppPacket {
        guard command.type == 20, command.bodyField == 22, let body = command.body else {
            throw Error.unexpectedCommand
        }
        let fields = try ProtoReader(data: body).allFields()
        switch command.subtype {
        case 0:
            // RPK の一覧（Rpk.rpkList = 1 → 繰り返しの rpkInfo = 1: id = 1, sha = 2）
            guard let rawList = fields.firstBytes(field: 1) else { return .appList([]) }
            let list = try ProtoReader(data: rawList).allFields()
            var apps: [ThirdPartyAppIdentity] = []
            for case let .bytes(number, data) in list where number == 1 {
                if let app = try? decodeIdentity(data) { apps.append(app) }
            }
            return .appList(apps)
        case 6:
            guard let basicInfo = fields.firstBytes(field: 5) else { throw Error.missingField }
            return .statusRequest(try decodeIdentity(basicInfo))
        case 9:
            guard let rawMessage = fields.firstBytes(field: 9) else { throw Error.missingField }
            let message = try ProtoReader(data: rawMessage).allFields()
            guard let basicInfo = message.firstBytes(field: 1),
                  let content = message.firstBytes(field: 2) else {
                throw Error.missingField
            }
            return .wearMessage(identity: try decodeIdentity(basicInfo), content: content)
        default:
            throw Error.unexpectedCommand
        }
    }

    /// 20/0: バンドに入っているアプリの一覧を求める。
    public static func listRequest() -> BandCommand {
        BandCommand(type: 20, subtype: 0)
    }

    /// 20/4: バンドのアプリを起動する（Rpk.rpkLaunch = 6 → app = 1（id・指紋）, wearPackage = 2）。
    /// 起動すると、バンドのアプリから 20/6（つないでよいかの問い合わせ）が来る。
    public static func launch(identity: ThirdPartyAppIdentity) -> BandCommand {
        var launch = ProtoWriter()
        launch.putBytes(field: 1, value: encodeIdentity(identity))
        launch.putString(field: 2, value: identity.packageName)
        var thirdPartyApp = ProtoWriter()
        thirdPartyApp.putBytes(field: 6, value: launch.data)
        return BandCommand(type: 20, subtype: 4, bodyField: 22, body: thirdPartyApp.data)
    }

    public static func status(identity: ThirdPartyAppIdentity, connected: Bool) -> BandCommand {
        var phoneStatus = ProtoWriter()
        phoneStatus.putBytes(field: 1, value: encodeIdentity(identity))
        phoneStatus.putVarint(field: 2, value: connected ? 1 : 2)

        var thirdPartyApp = ProtoWriter()
        thirdPartyApp.putBytes(field: 8, value: phoneStatus.data)
        return BandCommand(type: 20, subtype: 7, bodyField: 22, body: thirdPartyApp.data)
    }

    public static func phoneMessage(identity: ThirdPartyAppIdentity, content: Data) -> BandCommand {
        var message = ProtoWriter()
        message.putBytes(field: 1, value: encodeIdentity(identity))
        message.putBytes(field: 2, value: content)

        var thirdPartyApp = ProtoWriter()
        thirdPartyApp.putBytes(field: 9, value: message.data)
        return BandCommand(type: 20, subtype: 8, bodyField: 22, body: thirdPartyApp.data)
    }

    private static func encodeIdentity(_ identity: ThirdPartyAppIdentity) -> Data {
        var writer = ProtoWriter()
        writer.putString(field: 1, value: identity.packageName)
        writer.putBytes(field: 2, value: identity.fingerprint)
        return writer.data
    }

    private static func decodeIdentity(_ data: Data) throws -> ThirdPartyAppIdentity {
        let fields = try ProtoReader(data: data).allFields()
        guard let packageData = fields.firstBytes(field: 1),
              let packageName = String(data: packageData, encoding: .utf8),
              !packageName.isEmpty else {
            throw Error.invalidPackage
        }
        guard let fingerprint = fields.firstBytes(field: 2), !fingerprint.isEmpty else {
            throw Error.invalidFingerprint
        }
        return ThirdPartyAppIdentity(packageName: packageName, fingerprint: fingerprint)
    }
}
