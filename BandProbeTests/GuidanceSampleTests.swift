import Foundation
import XCTest
import TurnBitMotoBand
@testable import BandProbeCore

final class GuidanceSampleTests: XCTestCase {
    func testExamplesEncodeAsVersionOne() throws {
        let examples = GuidanceSample.examples
        XCTAssertEqual(examples.map(\.id), [
            "right", "left", "straight", "slight-right", "slight-left", "u-turn", "roundabout-exit-2",
            "merge", "near-destination", "long-road", "no-road", "rerouting", "arrived", "idle"
        ])
        XCTAssertEqual(examples.map(\.guidance.maneuver), [7, 6, 5, 11, 10, 14, 45, 16, 2, 5, 5, 0, 2, 0])
        XCTAssertEqual(examples.prefix(3).map(\.guidance.distance), [350, 50, 1200])
        XCTAssertEqual(examples[8].guidance.distance, 0)
        XCTAssertEqual(examples.map(\.guidance.state), Array(repeating: .guiding, count: 11) + [.rerouting, .arrived, .idle])
        XCTAssertTrue(examples[6].title.contains("出口2"))
        XCTAssertTrue(examples[10].guidance.road.isEmpty)

        for (index, example) in examples.enumerated() {
            let data = try example.guidance.encoded(sequence: UInt16(index), now: Date(timeIntervalSince1970: 0))
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertLessThanOrEqual(data.count, 200)
            XCTAssertEqual(Set(payload.keys).subtracting(["nm", "nd", "p"]),
                           ["v", "seq", "s", "m", "d", "r", "rt", "rd", "eta"])
            XCTAssertEqual(payload["v"] as? Int, 1)
            XCTAssertEqual(payload["seq"] as? Int, index)
            XCTAssertEqual(payload["m"] as? Int, Int(example.guidance.maneuver))
            XCTAssertEqual(payload["r"] as? String, example.guidance.road)
            XCTAssertEqual(payload["nm"] as? Int, example.guidance.nextManeuver.map(Int.init))
            XCTAssertEqual(payload["nd"] as? Int, example.guidance.nextDistance.map(Int.init))
            XCTAssertEqual(payload["p"] as? Int, example.guidance.progress.map(Int.init))
        }
        XCTAssertGreaterThan(examples[9].guidance.road.count, 30)
    }

    func testDriveRouteAndETA() throws {
        let drive = GuidanceSample.drive.map(\.guidance)
        XCTAssertEqual(drive.count, 72)
        XCTAssertEqual(drive[0...3].map(\.distance), [1200, 1186, 1172, 350])
        XCTAssertEqual(drive[3].maneuver, 7)
        XCTAssertEqual(drive[3].road, "国道1号")
        XCTAssertEqual(drive[28].distance, 0)
        XCTAssertEqual(drive[29].maneuver, 6)
        XCTAssertEqual(drive[29].road, "県道")
        XCTAssertEqual(drive[29].distance, 200)
        XCTAssertEqual(drive[43].distance, 0)
        XCTAssertEqual(drive.indices.filter { drive[$0].state == .rerouting }, Array(44...48))
        XCTAssertEqual(drive[49].distance, 300)
        XCTAssertEqual(drive[49].maneuver, 5)
        XCTAssertEqual(drive[70].distance, 0)
        XCTAssertEqual(drive[71].state, .arrived)
        XCTAssertEqual(drive[71].remainingDistance, 0)
        XCTAssertEqual(drive[0].nextManeuver, 7)
        XCTAssertEqual(drive[0].nextDistance, 1550)
        XCTAssertEqual(drive[3].nextManeuver, 6)
        XCTAssertEqual(drive[3].nextDistance, 550)
        XCTAssertNil(drive[29].nextManeuver)
        XCTAssertEqual(drive[0].progress, 0)
        XCTAssertEqual(drive[71].progress, 1000)
        for leg in [3...28, 29...43, 49...70] {
            for second in leg.dropFirst() {
                let change = drive[second - 1].distance - drive[second].distance
                XCTAssertTrue((13...15).contains(change))
            }
        }

        let start = Date(timeIntervalSince1970: 23 * 3600 + 59 * 60 + 30)
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        for (second, frame) in drive.enumerated() {
            XCTAssertEqual(frame.remainingTime, UInt32(71 - second))
            XCTAssertGreaterThanOrEqual(frame.remainingDistance, frame.distance)
            XCTAssertEqual(frame.progress, UInt16((2050 - frame.remainingDistance) * 1000 / 2050))
            if second > 0 { XCTAssertLessThanOrEqual(frame.remainingDistance, drive[second - 1].remainingDistance) }
            let data = try frame.encoded(sequence: UInt16(second), now: start.addingTimeInterval(Double(second)), timeZone: utc)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(payload["eta"] as? String, "00:00")
        }
    }

    func testDriveUsesTheSendQueueAtOneSecondIntervals() throws {
        var queue = BandSendQueue()
        queue.connected()
        var urgent: [Int] = []
        let drive = GuidanceSample.drive.map(\.guidance)
        for (second, frame) in drive.enumerated() {
            let time = Double(second)
            queue.offer(frame)
            var earlyQueue = queue
            if second > 0, let early = earlyQueue.take(now: time - 0.25) {
                urgent.append(second)
                XCTAssertEqual(early.guidance, frame)
            }
            let delivery = try XCTUnwrap(queue.take(now: time))
            XCTAssertEqual(delivery.guidance, frame)
            XCTAssertTrue(queue.acknowledge(delivery.sequence, now: time + 0.1))
        }
        XCTAssertEqual(urgent, [3, 29, 44, 49, 71])
        XCTAssertNil(queue.nextWake())
    }

    func testDelayedAckKeepsNewestSampleAndTimeoutLetsItThrough() throws {
        let frames = GuidanceSample.drive.map(\.guidance)
        var queue = BandSendQueue()
        queue.connected()
        queue.offer(frames[26])
        let beforeTurn = try XCTUnwrap(queue.take(now: 26))
        queue.offer(frames[27])
        queue.offer(frames[28])
        XCTAssertNil(queue.take(now: 28))
        queue.offer(frames[29])
        XCTAssertFalse(queue.acknowledge(beforeTurn.sequence, now: 29))
        XCTAssertTrue(queue.expire(now: 29))
        let afterTurn = try XCTUnwrap(queue.take(now: 29))
        XCTAssertEqual(afterTurn.guidance, frames[29])
        XCTAssertFalse(queue.acknowledge(beforeTurn.sequence, now: 29.1))
        XCTAssertTrue(queue.acknowledge(afterTurn.sequence, now: 29.1))
    }
}
