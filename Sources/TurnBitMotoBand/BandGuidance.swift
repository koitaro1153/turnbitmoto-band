import Foundation

public struct BandGuidance: Equatable {
    public enum State: String, Encodable {
        case guiding = "g"
        case rerouting = "r"
        case arrived = "a"
        case idle = "i"
    }

    public let state: State
    public let maneuver: UInt8
    public let distance: UInt32
    public let road: String
    public let remainingTime: UInt32
    public let remainingDistance: UInt32

    public static let idle = Self(state: .idle, maneuver: 0, distance: 0, road: "",
                           remainingTime: 0, remainingDistance: 0)

    public init(state: State, maneuver: UInt8, distance: UInt32, road: String,
         remainingTime: UInt32, remainingDistance: UInt32) {
        self.state = state
        self.maneuver = maneuver
        self.distance = distance
        self.road = String(road.prefix(40))
        self.remainingTime = remainingTime
        self.remainingDistance = remainingDistance
    }

    public func isUrgent(after previous: Self) -> Bool {
        state != previous.state || maneuver != previous.maneuver || road != previous.road
    }

    public func encoded(sequence: UInt16, now: Date, timeZone: TimeZone = .autoupdatingCurrent) throws -> Data {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let arrival = now.addingTimeInterval(TimeInterval(remainingTime))
        let eta = String(format: "%02d:%02d", calendar.component(.hour, from: arrival),
                         calendar.component(.minute, from: arrival))
        var payload = Payload(seq: sequence, s: state, m: maneuver, d: distance, r: road,
                              rt: remainingTime, rd: remainingDistance, eta: eta)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        var json = try encoder.encode(payload)
        while json.count > 200 && !payload.r.isEmpty {
            payload.r.removeLast()
            json = try encoder.encode(payload)
        }
        return json
    }

    private struct Payload: Encodable {
        let v = 1
        let seq: UInt16
        let s: State
        let m: UInt8
        let d: UInt32
        var r: String
        let rt: UInt32
        let rd: UInt32
        let eta: String
    }
}
