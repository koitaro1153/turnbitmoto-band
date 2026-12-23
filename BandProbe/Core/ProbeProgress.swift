import Foundation

enum ProbeApp: String, CaseIterable, Identifiable {
    case turnBitMoto = "dev.turnbitmoto.band"
    case guidanceTest = "dev.turnbitmoto.guidetest"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .turnBitMoto: return "TurnBitMoto"
        case .guidanceTest: return "案内テスト"
        }
    }
}

enum ProbeStage: Int, CaseIterable, Identifiable {
    case key, discovery, connection, authentication, session, single, continuous, keep, guidanceSamples

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .key: return "AuthKey"
        case .discovery: return "探す"
        case .connection: return "つなぐ"
        case .authentication: return "認証"
        case .session: return "アプリとつなぐ"
        case .single: return "1 回送る"
        case .continuous: return "送り続ける"
        case .keep: return "画面の点灯"
        case .guidanceSamples: return "案内の見本"
        }
    }
}

enum ProbeFailure: Error, Equatable {
    case noKey, keyImport, keychain
    case bluetooth(String)
    case wrongKey, noResponse, authentication, disconnected
    case fingerprint, send, keepRejected

    // Only fixed reason codes can reach the log. Bluetooth detail is for the UI.
    var code: String {
        switch self {
        case .noKey: return "no-key"
        case .keyImport: return "invalid-key-file-or-text"
        case .keychain: return "keychain"
        case .bluetooth: return "bluetooth"
        case .wrongKey: return "key-rejected"
        case .noResponse: return "timeout"
        case .authentication: return "authentication"
        case .disconnected: return "disconnected"
        case .fingerprint: return "signature-mismatch"
        case .send: return "send"
        case .keepRejected: return "screen-request-rejected"
        }
    }

    var message: String {
        switch self {
        case .noKey: return "鍵なし"
        case .keyImport: return "32 桁の16進文字列を入力するか、鍵のテキストファイルを選んでください"
        case .keychain: return "Keychain の読み書きに失敗しました"
        case .bluetooth(let reason): return reason
        case .wrongKey: return "バンドが認証を拒否しました。AuthKey を確認してください"
        case .noResponse: return "応答が時間内に届きませんでした"
        case .authentication: return "認証の通信に失敗しました"
        case .disconnected: return "バンドとの接続が切れました"
        case .fingerprint: return "バンドアプリの署名が変わりました。確認後に AuthKey を再登録してください"
        case .send: return "バンドへ送信できません"
        case .keepRejected: return "バンドが点灯要求を実行できませんでした"
        }
    }
}

struct ProbeProgress {
    struct Attempt: Equatable {
        let stage: ProbeStage
        fileprivate let number: Int
        fileprivate let started: TimeInterval
    }

    enum Result: Equatable {
        case waiting
        case running
        case success(TimeInterval)
        case failure(ProbeFailure, TimeInterval)

        var passed: Bool {
            if case .success = self { return true }
            return false
        }
    }

    private var results = Array(repeating: Result.waiting, count: ProbeStage.allCases.count)
    private var nextAttempt = 0
    private(set) var running: Attempt?

    subscript(_ stage: ProbeStage) -> Result { results[stage.rawValue] }

    func canBegin(_ stage: ProbeStage) -> Bool {
        guard running == nil else { return false }
        if stage == .guidanceSamples { return self[.session].passed }
        return ProbeStage.allCases.prefix(stage.rawValue).allSatisfy { self[$0].passed }
    }

    mutating func begin(_ stage: ProbeStage, at now: TimeInterval) -> Attempt? {
        guard canBegin(stage) else { return nil }
        if stage.rawValue <= ProbeStage.session.rawValue {
            reset(from: stage)
        } else if stage != .guidanceSamples {
            // The samples depend on the session and can run independently of stages 5–7.
            for index in stage.rawValue..<ProbeStage.guidanceSamples.rawValue { results[index] = .waiting }
        }
        nextAttempt += 1
        let attempt = Attempt(stage: stage, number: nextAttempt, started: now)
        running = attempt
        results[stage.rawValue] = .running
        return attempt
    }

    @discardableResult
    mutating func finish(_ attempt: Attempt, at now: TimeInterval, failure: ProbeFailure? = nil) -> TimeInterval? {
        guard running == attempt else { return nil }
        let elapsed = max(0, now - attempt.started)
        results[attempt.stage.rawValue] = failure.map { .failure($0, elapsed) } ?? .success(elapsed)
        running = nil
        return elapsed
    }

    mutating func reset(from stage: ProbeStage) {
        for i in stage.rawValue..<results.count { results[i] = .waiting }
        if let running, running.stage.rawValue >= stage.rawValue { self.running = nil }
    }
}
