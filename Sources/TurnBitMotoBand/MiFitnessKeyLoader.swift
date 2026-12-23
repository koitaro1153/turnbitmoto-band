// Adapted from Freeband's KeyLoader.
// Copyright (c) 2026 Mert Cobanov. SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md for the license.

import Foundation
#if os(Linux)
import CSQLite
#else
import SQLite3
#endif

public enum MiFitnessKeyLoader {
    public struct Device: Equatable, Sendable {
        public let name: String
        public let key: AuthKey

        public var keySuffix: String {
            key.bytes.suffix(2).map { String(format: "%02x", $0) }.joined()
        }
    }

    public enum Failure: String, LocalizedError {
        case noManifest = "manifest-missing"
        case unreadable = "manifest-unreadable"
        case noKeys = "no-device-keys"

        public var errorDescription: String? {
            switch self {
            case .noManifest: return "登録情報が見つかりません。Mi Fitness のフォルダを選んでください"
            case .unreadable: return "Mi Fitness の登録情報を読み取れませんでした"
            case .noKeys: return "登録情報に有効な機器の鍵がありません"
            }
        }
    }

    public static func load(from folder: URL) throws -> [Device] {
        #if os(iOS)
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        #endif

        let files = FileManager.default
        var unreadable = false
        guard let walker = files.enumerator(at: folder, includingPropertiesForKeys: nil, errorHandler: { _, _ in
            unreadable = true
            return true
        }) else {
            throw Failure.unreadable
        }
        var devices: [Device] = []
        var sawManifest = false
        for case let url as URL in walker
            where url.lastPathComponent == "manifest.sqlite" &&
                  url.deletingLastPathComponent().lastPathComponent == "VirtualDevice_registerList" {
            sawManifest = true
            do {
                for device in try readManifest(url) where !devices.contains(device) {
                    devices.append(device)
                }
            } catch {
                unreadable = true
            }
        }
        guard !devices.isEmpty else {
            if unreadable { throw Failure.unreadable }
            throw sawManifest ? Failure.noKeys : Failure.noManifest
        }
        return devices
    }

    private static func readManifest(_ manifest: URL) throws -> [Device] {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        #if os(iOS)
        attributes[.protectionKey] = FileProtectionType.complete
        #endif
        try files.createDirectory(at: work, withIntermediateDirectories: false, attributes: attributes)
        defer { try? files.removeItem(at: work) }
        let snapshot = work.appendingPathComponent("manifest.sqlite")
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: manifest.path + suffix)
            if !suffix.isEmpty && !files.fileExists(atPath: source.path) { continue }
            guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw Failure.unreadable
            }
            try files.copyItem(at: source, to: URL(fileURLWithPath: snapshot.path + suffix))
        }

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(snapshot.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw Failure.unreadable
        }
        var statement: OpaquePointer?
        let query = "SELECT inline_data, filename FROM manifest WHERE key LIKE 'registerList%' ORDER BY key"
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else {
            throw Failure.unreadable
        }
        defer { sqlite3_finalize(statement) }

        let dataFolder = manifest.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent("data")
        var devices: [Device] = []
        var unreadable = false
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            if let bytes = sqlite3_column_blob(statement, 0), sqlite3_column_bytes(statement, 0) > 0 {
                devices += parse(Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
            } else if let filename = sqlite3_column_text(statement, 1), filename.pointee != 0 {
                let count = Int(sqlite3_column_bytes(statement, 1))
                let name = String(decoding: UnsafeBufferPointer(start: filename, count: count), as: UTF8.self)
                let file = dataFolder.appendingPathComponent(name)
                if !name.contains("/"), !name.contains("\0"), name != ".", name != "..",
                   file.resolvingSymlinksInPath().path == file.path,
                   (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                   let blob = try? Data(contentsOf: file) {
                    devices += parse(blob)
                } else {
                    unreadable = true
                }
            }
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE, !unreadable || !devices.isEmpty else { throw Failure.unreadable }
        return devices
    }

    private static func parse(_ blob: Data) -> [Device] {
        let root = (try? PropertyListSerialization.propertyList(from: blob, format: nil))
            ?? (try? JSONSerialization.jsonObject(with: blob))
        guard let root else { return [] }
        let objects = (root as? [String: Any])?["$objects"] as? [Any]

        func text(_ value: Any?, remaining: Int = 16) -> String? {
            guard let value, remaining > 0 else { return nil }
            if let string = value as? String { return string }
            if let data = value as? Data { return data.map { String(format: "%02x", $0) }.joined() }
            if let index = Self.uidIndex(value), let objects {
                guard objects.indices.contains(index) else { return nil }
                return (objects[index] as? String) == "$null" ? nil : text(objects[index], remaining: remaining - 1)
            }
            switch value {
            case let wrapper as [String: Any]:
                return text(wrapper["NS.string"], remaining: remaining - 1)
                    ?? text(wrapper["NS.bytes"], remaining: remaining - 1)
                    ?? text(wrapper["NS.data"], remaining: remaining - 1)
            default: return nil
            }
        }

        func device(_ fields: [String: Any]) -> Device? {
            guard let field = fields.keys.first(where: {
                $0.lowercased().replacingOccurrences(of: "_", with: "") == "encryptkey"
            }), var hex = text(fields[field]) else { return nil }
            if hex.lowercased().hasPrefix("0x") { hex.removeFirst(2) }
            guard let key = try? AuthKey(hex: hex) else { return nil }
            let name = text(fields["name"]) ?? text(fields["deviceName"]) ?? ""
            return Device(name: safeName(name), key: key)
        }

        if let objects {
            return objects.compactMap { object in
                guard let fields = object as? [String: Any] else { return nil }
                guard let names = fields["NS.keys"] as? [Any], let values = fields["NS.objects"] as? [Any] else {
                    return device(fields)
                }
                var decoded: [String: Any] = [:]
                for (name, value) in zip(names, values) {
                    if let name = text(name) { decoded[name] = value }
                }
                return device(decoded)
            }
        }

        func walk(_ node: Any) -> [Device] {
            if let fields = node as? [String: Any] {
                return [device(fields)].compactMap { $0 } + fields.values.flatMap(walk)
            }
            return (node as? [Any])?.flatMap(walk) ?? []
        }
        return walk(root)
    }

    // Foundation represents binary archive references with a private UID type.
    private static func uidIndex(_ value: Any) -> Int? {
        if let dictionary = value as? [String: Any] { return dictionary["CF$UID"] as? Int }
        #if os(Linux)
        guard String(describing: type(of: value)).contains("KeyedArchiverUID") else { return nil }
        return Mirror(reflecting: value).children.first { $0.label == "value" }
            .flatMap { $0.value as? UInt32 }.map(Int.init)
        #else
        guard !(value is [Any]) else { return nil }
        let description = String(describing: value)
        guard description.contains("CFKeyedArchiverUID"),
              let range = description.range(of: #"value = [0-9]+"#, options: .regularExpression) else { return nil }
        return Int(description[range].dropFirst("value = ".count))
        #endif
    }

    private static func safeName(_ name: String) -> String {
        let pattern = #"(?i)(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}|(?:[0-9a-f]{4}\.){2}[0-9a-f]{4}|[0-9a-f]{12,}"#
        let redacted = name.replacingOccurrences(of: pattern, with: "…", options: .regularExpression)
        let singleLine = redacted.components(separatedBy: .controlCharacters.union(.newlines)).joined(separator: " ")
        let displayName = String(singleLine.trimmingCharacters(in: .whitespaces).prefix(80))
        return displayName.isEmpty ? "名前なし" : displayName
    }
}
