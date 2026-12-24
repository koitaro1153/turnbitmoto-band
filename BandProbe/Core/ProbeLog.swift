import Foundation
import TurnBitMotoBand

@MainActor
final class ProbeLog {
    enum Direction: String { case transmit = "TX", receive = "RX" }
    enum Command: String {
        case listRequest = "20/0"
        case appList = "20/0 list"
        case launch = "20/4"
        case sessionRequest = "20/6"
        case sessionStatus = "20/7"
        case guidance = "20/8 guidance"
        case probe = "20/8 probe"
        case keep = "20/8 keep"
        case acknowledgement = "20/9 ack"
        case keepResult = "20/9 keep"
    }
    enum SampleResult {
        case sent, acknowledged(TimeInterval), timeout
    }

    enum Event {
        case started(ProbeStage)
        case finished(ProbeStage, elapsed: TimeInterval, failure: ProbeFailure?)
        case command(Direction, Command, bytes: Int, number: UInt32? = nil)
        case continuous(ProbeStatistics)
        case sample(GuidanceSample, sequence: UInt16, result: SampleResult)
        case sampleKeep(Bool, failure: ProbeFailure?)
        case miFitnessDevices(Int)
        case miFitnessSelected(String)
        case miFitnessKeyCopied(String)
        case miFitnessFailed(MiFitnessKeyLoader.Failure)
        case locationUnavailable
        case disconnected
    }

    private let file: FileHandle?
    private(set) var fileName: String?
    private(set) var fileFailed = false
    private(set) var lines: [String] = []
    private let formatter = ISO8601DateFormatter()

    init(directory: URL?) {
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        #else
        let attributes: [FileAttributeKey: Any] = [:]
        #endif
        if let url = directory?.appendingPathComponent("bandprobe-\(stamp).log"),
           FileManager.default.createFile(atPath: url.path, contents: nil, attributes: attributes) {
            file = try? FileHandle(forWritingTo: url)
            fileName = file == nil ? nil : url.lastPathComponent
        } else {
            file = nil
        }
        fileFailed = file == nil
    }

    func append(_ event: Event, date: Date = Date()) {
        let detail: String
        switch event {
        case .started(let stage): detail = "stage=\(stage.rawValue) start"
        case .finished(let stage, let elapsed, let failure):
            detail = "stage=\(stage.rawValue) \(failure?.code ?? "ok") ms=\(Int(elapsed * 1000))"
        case .command(let direction, let command, let bytes, let number):
            let sequence = number.map { " number=\($0)" } ?? ""
            detail = "\(direction.rawValue) \(command.rawValue) bytes=\(bytes)\(sequence)"
        case .continuous(let stats):
            let average = stats.averageDelay.map { String(Int($0 * 1000)) } ?? "-"
            let maximum = stats.maximumDelay.map { String(Int($0 * 1000)) } ?? "-"
            detail = "stage=6 sent=\(stats.sent) ack=\(stats.acknowledged) missing=\(stats.missing) avg-ms=\(average) max-ms=\(maximum)"
        case .sample(let sample, let sequence, let result):
            let outcome: String
            switch result {
            case .sent: outcome = "sent"
            case .acknowledged(let elapsed): outcome = "ack ms=\(Int(elapsed * 1000))"
            case .timeout: outcome = "timeout"
            }
            detail = "stage=8 sample=\(sample.id) m=\(sample.guidance.maneuver) number=\(sequence) \(outcome)"
        case .sampleKeep(let keep, let failure):
            detail = "stage=8 keep=\(keep) \(failure?.code ?? "ok")"
        case .locationUnavailable: detail = "location unavailable"
        case .miFitnessDevices(let count): detail = "stage=0 mi-fitness devices=\(count)"
        case .miFitnessSelected(let name): detail = "stage=0 mi-fitness selected=\(name)"
        case .miFitnessKeyCopied(let name): detail = "鍵をコピーした（\(name)）"
        case .miFitnessFailed(let failure): detail = "stage=0 mi-fitness \(failure.rawValue)"
        case .disconnected: detail = "disconnect"
        }
        let line = "\(formatter.string(from: date)) \(detail)"
        lines.append(line)
        if lines.count > 200 { lines.removeFirst() }
        if let file {
            do { try file.write(contentsOf: Data((line + "\n").utf8)) }
            catch { fileFailed = true }
        }
    }
}
