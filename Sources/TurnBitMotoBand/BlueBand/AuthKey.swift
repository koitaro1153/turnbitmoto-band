// Derived from BlueBand Map (f470c620).
// Copyright 2026 LordierClaw. SPDX-License-Identifier: Apache-2.0
// TurnBitMoto validates ASCII hex before decoding input.

import Foundation

public struct AuthKey: Equatable, Sendable {
    public enum ValidationError: Error, Equatable {
        case invalidLength
        case invalidHex
    }

    public let bytes: Data

    public init(hex: String) throws {
        let normalized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.utf8.count == 32 else {
            throw ValidationError.invalidLength
        }

        let characters = Array(normalized.utf8)
        guard characters.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else {
            throw ValidationError.invalidHex
        }
        var decoded = Data(capacity: 16)
        for index in stride(from: 0, to: characters.count, by: 2) {
            let pair = String(decoding: characters[index..<(index + 2)], as: UTF8.self)
            guard let byte = UInt8(pair, radix: 16) else { throw ValidationError.invalidHex }
            decoded.append(byte)
        }

        bytes = decoded
    }

    public init(bytes: Data) throws {
        guard bytes.count == 16 else {
            throw ValidationError.invalidLength
        }
        self.bytes = bytes
    }
}
