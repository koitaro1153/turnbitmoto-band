#if os(iOS)
import Foundation
import Security

public enum BandKeychain {
    public struct Credentials: Codable {
        public let key: Data
        public var fingerprint: Data?
        // The original field remains the pin for dev.turnbitmoto.band.
        public var appFingerprints: [String: Data]?

        public init(key: Data, fingerprint: Data?) {
            self.key = key
            self.fingerprint = fingerprint
        }
    }

    private enum Failure: Error { case operation }
    private static let identity: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.turnbitmoto.band",
        kSecAttrAccount as String: "credentials"
    ]

    public static func load() throws -> Credentials? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw Failure.operation }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    public static func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let values: [String: Any] = [kSecValueData as String: data]
        let update = SecItemUpdate(identity as CFDictionary, values as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw Failure.operation }
        var item = identity.merging(values) { _, value in value }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.operation }
    }

    public static func importKey(from url: URL) throws -> AuthKey {
        let securityScoped = url.startAccessingSecurityScopedResource()
        defer { if securityScoped { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let bytes = try file.read(upToCount: 257) ?? Data()
        guard bytes.count <= 256, let hex = String(data: bytes, encoding: .utf8) else {
            throw AuthKey.ValidationError.invalidHex
        }
        return try AuthKey(hex: hex)
    }
}
#endif
