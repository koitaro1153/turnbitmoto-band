import Foundation
import TurnBitMotoBand
import XCTest
#if os(Linux)
import CSQLite
#else
import SQLite3
#endif

final class MiFitnessKeyLoaderChecks: XCTestCase {
    private enum FixtureError: Error { case database }

    func testSyntheticRegisterList() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: root) }

        expectFailure(.noManifest, at: root)
        let register = root.appendingPathComponent("Mi Fitness/cache/account/VirtualDevice_registerList")
        let dataFolder = register.appendingPathComponent("data")
        try files.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        let manifest = register.appendingPathComponent("manifest.sqlite")
        try Data("fixture".utf8).write(to: manifest)
        expectFailure(.unreadable, at: root)
        try files.removeItem(at: manifest)

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(manifest.path, &db) == SQLITE_OK else { throw FixtureError.database }
        func execute(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw FixtureError.database }
        }
        try execute("""
            PRAGMA journal_mode=WAL;
            PRAGMA wal_autocheckpoint=0;
            CREATE TABLE manifest (key TEXT PRIMARY KEY, inline_data BLOB, filename TEXT);
            PRAGMA wal_checkpoint(TRUNCATE);
            """)

        let firstBytes = Data(0..<16)
        let secondBytes = Data(16..<32)
        let thirdBytes = Data(32..<48)
        let fourthBytes = Data(48..<64)
        let fixtureMAC = (0..<6).map { String(format: "%02X", $0) }.joined(separator: ":")
        let archived = try NSKeyedArchiver.archivedData(withRootObject: [
            ["deviceName": "Test Band A " + fixtureMAC + "\n", "encryptKey": firstBytes],
            ["deviceName": "Ignore invalid", "encryptKey": Data([0])]
        ], requiringSecureCoding: true)
        let json = try JSONSerialization.data(withJSONObject: [
            ["name": "Test Band B", "encrypt_key": "0x" + hex(secondBytes)],
            ["name": "Test Band B", "encrypt_key": hex(secondBytes)]
        ])
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "name": "Test Band C", "encryptKey": thirdBytes
        ], format: .binary, options: 0)
        let customArchive = try PropertyListSerialization.data(fromPropertyList: [
            "$objects": ["$null", [
                "deviceName": ["CF$UID": 2], "encryptKey": ["CF$UID": 3]
            ], "Test Band D", ["NS.bytes": ["CF$UID": 4]], fourthBytes]
        ], format: .xml, options: 0)

        try execute("INSERT INTO manifest VALUES ('unrelated', X'\(hex(plist))', NULL)")
        expectFailure(.noKeys, at: root)
        try json.write(to: register.appendingPathComponent("outside"))
        try execute("INSERT INTO manifest VALUES ('registerList_traversal', NULL, '../outside')")
        expectFailure(.unreadable, at: root)
        try execute("DELETE FROM manifest WHERE key = 'registerList_traversal'")

        try json.write(to: dataFolder.appendingPathComponent("external"))
        try execute("""
            INSERT INTO manifest VALUES ('registerList_a', X'\(hex(archived))', NULL);
            INSERT INTO manifest VALUES ('registerList_b', NULL, 'external');
            INSERT INTO manifest VALUES ('registerList_c', X'\(hex(plist))', NULL);
            INSERT INTO manifest VALUES ('registerList_d', X'\(hex(customArchive))', NULL);
            """)
        let sourceFiles = ["", "-wal", "-shm"].map { URL(fileURLWithPath: manifest.path + $0) }
        let original = try sourceFiles.map { try Data(contentsOf: $0) }
        let found = try MiFitnessKeyLoader.load(from: root)
        XCTAssertEqual(found.map(\.name), ["Test Band A …", "Test Band B", "Test Band C", "Test Band D"])
        XCTAssertEqual(found.map(\.key.bytes), [firstBytes, secondBytes, thirdBytes, fourthBytes])
        precondition(found.first?.keySuffix == String(hex(firstBytes).suffix(4)))
        let after = try sourceFiles.map { try Data(contentsOf: $0) }
        precondition(original == after, "Import changed the source database")
    }

    private func expectFailure(_ expected: MiFitnessKeyLoader.Failure, at folder: URL) {
        do {
            _ = try MiFitnessKeyLoader.load(from: folder)
            preconditionFailure("Expected import to fail")
        } catch {
            precondition(error as? MiFitnessKeyLoader.Failure == expected, "Unexpected import failure")
        }
    }

    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
