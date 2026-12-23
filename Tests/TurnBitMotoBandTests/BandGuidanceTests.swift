import XCTest
import TurnBitMotoBand

final class BandGuidanceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 0)
    private let utc = TimeZone(secondsFromGMT: 0)!

    func testStatesAndZeroDistance() throws {
        let states: [(BandGuidance.State, String)] = [
            (.idle, "i"), (.guiding, "g"), (.rerouting, "r"), (.arrived, "a")
        ]
        for (state, status) in states {
            let guidance = BandGuidance(state: state, maneuver: 7, distance: 0, road: "",
                                        remainingTime: 0, remainingDistance: 0)
            let json = try decode(guidance.encoded(sequence: 12, now: now, timeZone: utc))
            XCTAssertEqual(Set(json.keys), ["v", "seq", "s", "m", "d", "r", "rt", "rd", "eta"])
            XCTAssertEqual(json["v"] as? Int, 1)
            XCTAssertEqual(json["seq"] as? Int, 12)
            XCTAssertEqual(json["s"] as? String, status)
            XCTAssertEqual(json["m"] as? Int, 7)
            XCTAssertEqual(json["d"] as? Int, 0)
        }
    }

    func testLongRoadIsTruncatedAtCharacterAndByteBoundaries() throws {
        let asciiGuidance = BandGuidance(state: .idle, maneuver: 0, distance: 0,
                                         road: String(repeating: "a", count: 60),
                                         remainingTime: 0, remainingDistance: 0)
        let ascii = try asciiGuidance.encoded(sequence: 0, now: now, timeZone: utc)
        XCTAssertEqual(try decode(ascii)["r"] as? String, String(repeating: "a", count: 40))

        let grapheme = "👩🏽‍🚀"
        let unicodeGuidance = BandGuidance(state: .idle, maneuver: 0, distance: 0,
                                           road: String(repeating: grapheme, count: 60),
                                           remainingTime: 0, remainingDistance: 0)
        let unicode = try unicodeGuidance.encoded(sequence: .max, now: now, timeZone: utc)
        let road = try XCTUnwrap(decode(unicode)["r"] as? String)
        XCTAssertLessThanOrEqual(unicode.count, 200)
        XCTAssertFalse(road.isEmpty)
        XCTAssertEqual(road, String(repeating: grapheme, count: road.count))
    }

    func testETAUsesLocalTimeAndCrossesMidnight() throws {
        let jst = TimeZone(secondsFromGMT: 9 * 3600)!
        let local2359 = now.addingTimeInterval(14 * 3600 + 59 * 60)
        let guidance = BandGuidance(state: .idle, maneuver: 0, distance: 0, road: "",
                                    remainingTime: 120, remainingDistance: 0)
        let json = try decode(guidance.encoded(sequence: 2, now: local2359, timeZone: jst))
        XCTAssertEqual(json["eta"] as? String, "00:01")
        XCTAssertEqual(json["rt"] as? Int, 120)
    }

    func testOptionalNextTurnAndProgressRespectThePayloadBudget() throws {
        let guidance = BandGuidance(state: .guiding, maneuver: .max, distance: .max,
                                    road: String(repeating: "道", count: 40),
                                    remainingTime: .max, remainingDistance: .max,
                                    nextManeuver: 0, nextDistance: 0, progress: 0)
        let data = try guidance.encoded(sequence: .max, now: now, timeZone: utc)
        let json = try decode(data)
        XCTAssertLessThanOrEqual(data.count, 200)
        XCTAssertEqual(json["nm"] as? Int, 0)
        XCTAssertEqual(json["nd"] as? Int, 0)
        XCTAssertEqual(json["p"] as? Int, 0)
        let road = try XCTUnwrap(json["r"] as? String)
        XCTAssertTrue(guidance.road.hasPrefix(road))
        XCTAssertLessThan(road.count, guidance.road.count)

        let partial = BandGuidance(state: .guiding, maneuver: 5, distance: 0, road: "",
                                   remainingTime: 0, remainingDistance: 0, nextManeuver: 7, progress: 1001)
        let partialJSON = try decode(partial.encoded(sequence: 0, now: now, timeZone: utc))
        XCTAssertNil(partialJSON["nm"])
        XCTAssertNil(partialJSON["nd"])
        XCTAssertEqual(partialJSON["p"] as? Int, 1000)
    }

    private func decode(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

final class BandSendQueueTests: XCTestCase {
    func testTurnsRoadNamesAndStateChangesSendImmediately() throws {
        var queue = BandSendQueue()
        queue.connected()
        queue.offer(guidance())
        for (index, next) in [guidance(turn: 7), guidance(turn: 7, road: "B"),
                              guidance(state: .rerouting), guidance(state: .arrived), guidance(state: .idle)].enumerated() {
            let time = Double(index) * 0.1
            let sent = try XCTUnwrap(queue.take(now: time))
            XCTAssertTrue(queue.acknowledge(sent.sequence, now: time))
            queue.offer(next)
            XCTAssertEqual(queue.nextWake(), 0)
        }
        XCTAssertEqual(queue.take(now: 0.5)?.guidance.state, .idle)
    }

    func testDistanceUsesSingleLatestSlotAndOneSecondThrottle() throws {
        var queue = BandSendQueue()
        queue.connected()
        queue.offer(guidance(distance: 350))
        let first = try XCTUnwrap(queue.take(now: 10))
        queue.offer(guidance(distance: 325))
        queue.offer(guidance(distance: 300))
        XCTAssertNil(queue.take(now: 11))
        XCTAssertTrue(queue.acknowledge(first.sequence, now: 10.5))
        XCTAssertNil(queue.take(now: 10.99))
        XCTAssertEqual(queue.nextWake(), 11)
        let next = try XCTUnwrap(queue.take(now: 11))
        XCTAssertEqual(next.guidance.distance, 300)
        XCTAssertTrue(queue.acknowledge(next.sequence, now: 11.1))
        XCTAssertNil(queue.take(now: 12))
    }

    func testTimeoutDropsOldDeliveryAndIgnoresLateACK() throws {
        var queue = BandSendQueue(nextSequence: .max)
        queue.connected()
        queue.offer(guidance(distance: 90))
        let first = try XCTUnwrap(queue.take(now: 0))
        XCTAssertEqual(first.sequence, .max)
        queue.offer(guidance(turn: 7, distance: 100))
        XCTAssertFalse(queue.expire(now: 2.99))
        XCTAssertNil(queue.take(now: 2.99))
        XCTAssertTrue(queue.expire(now: 3))
        let next = try XCTUnwrap(queue.take(now: 3))
        XCTAssertEqual(next.sequence, 0)
        XCTAssertEqual(next.guidance.maneuver, 7)
        XCTAssertFalse(queue.acknowledge(first.sequence, now: 3.1))
        XCTAssertTrue(queue.acknowledge(next.sequence, now: 3.1))
    }

    func testReconnectSendsCurrentSnapshotOnce() throws {
        var queue = BandSendQueue()
        queue.connected()
        queue.offer(guidance(distance: 200))
        let first = try XCTUnwrap(queue.take(now: 10))
        queue.offer(guidance(distance: 190))
        queue.disconnected()
        XCTAssertNil(queue.take(now: 11))
        queue.offer(guidance(state: .idle))
        XCTAssertFalse(queue.acknowledge(first.sequence, now: 11))
        queue.connected()
        let next = try XCTUnwrap(queue.take(now: 11))
        XCTAssertEqual(next.guidance.state, .idle)
        XCTAssertTrue(queue.acknowledge(next.sequence, now: 11))
        XCTAssertNil(queue.take(now: 15))
    }

    private func guidance(state: BandGuidance.State = .guiding, turn: UInt8 = 6,
                          road: String = "A", distance: UInt32 = 350) -> BandGuidance {
        BandGuidance(state: state, maneuver: turn, distance: distance, road: road,
                     remainingTime: 0, remainingDistance: 0)
    }
}
