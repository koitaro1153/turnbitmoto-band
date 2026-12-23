import Foundation

struct ProbeStatistics {
    private var pending: [UInt32: TimeInterval] = [:]
    private var totalDelay: TimeInterval = 0
    private(set) var sent = 0
    private(set) var acknowledged = 0
    private(set) var maximumDelay: TimeInterval?
    private(set) var lastAcknowledged: TimeInterval?

    var missing: Int { sent - acknowledged }
    var averageDelay: TimeInterval? { acknowledged == 0 ? nil : totalDelay / Double(acknowledged) }

    mutating func send(_ number: UInt32, at now: TimeInterval) {
        pending[number] = now
        sent += 1
    }

    mutating func failedToSend(_ number: UInt32) {
        if pending.removeValue(forKey: number) != nil { sent -= 1 }
    }

    @discardableResult
    mutating func acknowledge(_ number: UInt32, at now: TimeInterval) -> Bool {
        guard let time = pending.removeValue(forKey: number) else { return false }
        let delay = max(0, now - time)
        acknowledged += 1
        totalDelay += delay
        maximumDelay = max(maximumDelay ?? 0, delay)
        lastAcknowledged = now
        return true
    }

    func secondsSinceLastAcknowledgement(at now: TimeInterval) -> TimeInterval? {
        lastAcknowledged.map { max(0, now - $0) }
    }
}
