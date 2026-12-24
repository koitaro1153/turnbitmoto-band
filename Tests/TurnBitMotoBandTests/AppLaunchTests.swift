import Foundation
import XCTest
@testable import TurnBitMotoBand

/// バンドのアプリの一覧（20/0）と起動（20/4）の命令。値はすべて架空。
final class AppLaunchTests: XCTestCase {
    private let app = ThirdPartyAppIdentity(packageName: "dev.turnbitmoto.band", fingerprint: Data([1, 2, 3, 4]))

    func testListRequestIsTypeTwentySubtypeZeroWithoutBody() {
        let command = ThirdPartyAppCodec.listRequest()
        XCTAssertEqual(command.type, 20)
        XCTAssertEqual(command.subtype, 0)
        XCTAssertNil(command.body)
    }

    func testLaunchCarriesIdentityAndPackage() throws {
        let command = ThirdPartyAppCodec.launch(identity: app)
        XCTAssertEqual(command.type, 20)
        XCTAssertEqual(command.subtype, 4)
        XCTAssertEqual(command.bodyField, 22)
        let rpk = try ProtoReader(data: XCTUnwrap(command.body)).allFields()
        let launch = try ProtoReader(data: XCTUnwrap(rpk.firstBytes(field: 6))).allFields()
        let identity = try ProtoReader(data: XCTUnwrap(launch.firstBytes(field: 1))).allFields()
        XCTAssertEqual(identity.firstBytes(field: 1), Data("dev.turnbitmoto.band".utf8))
        XCTAssertEqual(identity.firstBytes(field: 2), Data([1, 2, 3, 4]))
        XCTAssertEqual(launch.firstBytes(field: 2), Data("dev.turnbitmoto.band".utf8))
    }

    func testDecodesAppListReply() throws {
        func entry(_ name: String, _ sha: [UInt8]) -> Data {
            var w = ProtoWriter(); w.putString(field: 1, value: name); w.putBytes(field: 2, value: Data(sha))
            w.putString(field: 5, value: "表示名"); return w.data
        }
        var list = ProtoWriter()
        list.putBytes(field: 1, value: entry("dev.turnbitmoto.band", [1, 2, 3, 4]))
        list.putBytes(field: 1, value: entry("com.example.other", [9]))
        var rpk = ProtoWriter(); rpk.putBytes(field: 1, value: list.data)
        let reply = BandCommand(type: 20, subtype: 0, bodyField: 22, body: rpk.data)
        XCTAssertEqual(try ThirdPartyAppCodec.decode(reply),
                       .appList([app, ThirdPartyAppIdentity(packageName: "com.example.other", fingerprint: Data([9]))]))
    }
}
