import Foundation
import XCTest
@testable import BandProbeCore

final class ProbeChecks: XCTestCase {
    func testProgress() {
        var progress = ProbeProgress()
        let peer = MockPeer()
        for stage in ProbeStage.allCases where stage != .guidanceSamples {
            if let next = ProbeStage(rawValue: stage.rawValue + 1), next != .guidanceSamples {
                precondition(progress.begin(next, at: 0) == nil)
            }
            let first = progress.begin(stage, at: 1)!
            precondition(progress[stage] == .running)
            precondition(progress.begin(stage, at: 2) == nil)
            if let reason = peer.failure(for: stage) {
                progress.finish(first, at: 3, failure: reason)
                precondition(progress[stage] == .failure(reason, 2))
                precondition(!reason.message.isEmpty)
                if let next = ProbeStage(rawValue: stage.rawValue + 1), next != .guidanceSamples {
                    precondition(!progress.canBegin(next))
                }
            } else {
                progress.finish(first, at: 3)
            }
            let retry = progress.begin(stage, at: 4)!
            precondition(progress.finish(first, at: 6) == nil)
            progress.finish(retry, at: 5)
            precondition(progress[stage] == .success(1))
        }
        let keep = progress.begin(.keep, at: 7)!
        progress.reset(from: .discovery)
        precondition(progress.finish(keep, at: 8) == nil)
        precondition(progress.canBegin(.discovery))
        precondition(!progress.canBegin(.connection))
        precondition(progress[.key].passed)
    }

    func testSamplesOnlyRequireSession() {
        var progress = ProbeProgress()
        XCTAssertFalse(progress.canBegin(.guidanceSamples))
        for stage in ProbeStage.allCases.prefix(5) {
            let attempt = progress.begin(stage, at: 0)!
            XCTAssertFalse(progress.canBegin(.guidanceSamples))
            progress.finish(attempt, at: 1)
        }

        for stage in [ProbeStage.single, .continuous, .keep] {
            XCTAssertEqual(progress[stage], .waiting)
        }
        let sample = progress.begin(.guidanceSamples, at: 1)!
        XCTAssertFalse(progress.canBegin(.single))
        progress.finish(sample, at: 2, failure: .noResponse)
        XCTAssertTrue(progress.canBegin(.guidanceSamples))
        let retry = progress.begin(.guidanceSamples, at: 2)!
        progress.finish(retry, at: 3)
        let single = progress.begin(.single, at: 3)!
        progress.finish(single, at: 4, failure: .noResponse)
        XCTAssertTrue(progress[.guidanceSamples].passed)
        XCTAssertTrue(progress.canBegin(.guidanceSamples))

        progress.reset(from: .discovery)
        XCTAssertEqual(progress[.guidanceSamples], .waiting)
        XCTAssertFalse(progress.canBegin(.guidanceSamples))
    }

    func testStatistics() {
        var stats = ProbeStatistics()
        precondition(stats.averageDelay == nil && stats.maximumDelay == nil)
        precondition(stats.secondsSinceLastAcknowledgement(at: 3) == nil)
        stats.send(65_536, at: 1)
        stats.send(65_537, at: 2)
        stats.send(65_538, at: 3)
        stats.send(65_539, at: 4)
        stats.failedToSend(65_539)
        precondition(!stats.acknowledge(123, at: 4))
        precondition(stats.acknowledge(65_538, at: 4))
        precondition(stats.acknowledge(65_536, at: 5))
        precondition(!stats.acknowledge(65_538, at: 6))
        precondition(stats.sent == 3 && stats.acknowledged == 2 && stats.missing == 1)
        precondition(stats.averageDelay == 2.5 && stats.maximumDelay == 4)
        precondition(stats.secondsSinceLastAcknowledgement(at: 8) == 3)
        precondition(stats.acknowledge(65_537, at: 8))
        precondition(stats.missing == 0 && stats.maximumDelay == 6)
        precondition(stats.secondsSinceLastAcknowledgement(at: 8) == 0)
    }

    @MainActor
    func testLog() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = ProbeLog(directory: directory)
        precondition(!log.fileFailed)
        let date = Date(timeIntervalSince1970: 0)
        let simulatedDiagnostic = "mock credential, device identifier, encrypted bytes, person and position"
        log.append(.started(.connection), date: date)
        log.append(.finished(.connection, elapsed: 0.25, failure: .bluetooth(simulatedDiagnostic)), date: date)
        log.append(.command(.transmit, .probe, bytes: 40, number: 65_536), date: date)
        log.append(.command(.receive, .acknowledgement, bytes: 42, number: 65_536), date: date)
        log.append(.miFitnessDevices(2), date: date)
        log.append(.miFitnessSelected("Test Band"), date: date)
        log.append(.miFitnessKeyCopied("Test Band"), date: date)
        log.append(.miFitnessFailed(.unreadable), date: date)
        let sample = GuidanceSample.examples[0]
        log.append(.sample(sample, sequence: 4, result: .sent), date: date)
        log.append(.sample(sample, sequence: 4, result: .acknowledged(0.125)), date: date)
        let file = try String(contentsOf: directory.appendingPathComponent(log.fileName!), encoding: .utf8)
        precondition(file == log.lines.joined(separator: "\n") + "\n")
        precondition(file.contains("1970-01-01T00:00:00.000Z stage=2 bluetooth ms=250"))
        precondition(file.contains("TX 20/8 probe bytes=40 number=65536"))
        XCTAssertTrue(file.contains("stage=8 sample=right m=7 number=4 sent"))
        XCTAssertTrue(file.contains("stage=8 sample=right m=7 number=4 ack ms=125"))
        precondition(!file.contains(simulatedDiagnostic))
        precondition(file.contains("mi-fitness devices=2"))
        precondition(file.contains("mi-fitness selected=Test Band"))
        XCTAssertEqual(log.lines.filter { $0.contains("鍵をコピーした") },
                       ["1970-01-01T00:00:00.000Z 鍵をコピーした（Test Band）"])
        precondition(file.contains("mi-fitness manifest-unreadable"))
        for _ in 1...200 { log.append(.disconnected, date: date) }
        precondition(log.lines.count == 200)
        let complete = try String(contentsOf: directory.appendingPathComponent(log.fileName!), encoding: .utf8)
        precondition(complete.split(separator: "\n").count == 210)
        let unavailable = ProbeLog(directory: nil)
        unavailable.append(.disconnected, date: date)
        precondition(unavailable.fileFailed && unavailable.lines.count == 1)
    }
}

private struct MockPeer {
    func failure(for stage: ProbeStage) -> ProbeFailure? {
        switch stage {
        case .key: return .noKey
        case .discovery: return .bluetooth("模擬のバンドなし")
        case .connection: return .disconnected
        case .authentication: return .wrongKey
        case .session, .single, .continuous, .guidanceSamples: return .noResponse
        case .keep: return .keepRejected
        }
    }
}
