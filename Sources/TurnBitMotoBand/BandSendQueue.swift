import Foundation

public struct BandSendQueue {
    public struct Delivery {
        public let sequence: UInt16
        public let guidance: BandGuidance
    }

    public private(set) var latest = BandGuidance.idle
    private var lastSent: BandGuidance?
    private var ready = false
    private var inFlight: (sequence: UInt16, deadline: TimeInterval)?
    private var nextSequence: UInt16
    private var sentAt: TimeInterval = 0

    public init(nextSequence: UInt16 = 0) {
        self.nextSequence = nextSequence
    }

    public mutating func offer(_ guidance: BandGuidance) { latest = guidance }

    public mutating func connected() {
        ready = true
        lastSent = nil
    }

    public mutating func disconnected() {
        ready = false
        inFlight = nil
        lastSent = nil
    }

    public mutating func acknowledge(_ sequence: UInt16, now: TimeInterval) -> Bool {
        guard let inFlight, inFlight.sequence == sequence, now < inFlight.deadline else { return false }
        self.inFlight = nil
        return true
    }

    @discardableResult
    public mutating func expire(now: TimeInterval) -> Bool {
        guard let inFlight, now >= inFlight.deadline else { return false }
        self.inFlight = nil
        return true
    }

    public func nextWake() -> TimeInterval? {
        guard ready else { return nil }
        if let inFlight { return inFlight.deadline }
        guard let lastSent else { return 0 }
        guard latest != lastSent else { return nil }
        return latest.isUrgent(after: lastSent) ? 0 : sentAt + 1
    }

    public mutating func take(now: TimeInterval) -> Delivery? {
        guard inFlight == nil, let wake = nextWake(), wake <= now else { return nil }
        let sequence = nextSequence
        nextSequence &+= 1
        lastSent = latest
        sentAt = now
        inFlight = (sequence, now + 3)
        return Delivery(sequence: sequence, guidance: latest)
    }
}
