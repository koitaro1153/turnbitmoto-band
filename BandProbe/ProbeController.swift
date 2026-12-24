import Combine
import Foundation
import TurnBitMotoBand

@MainActor
final class ProbeController: ObservableObject {
    @Published private(set) var progress = ProbeProgress()
    @Published private(set) var discovery: BandBluetooth.Discovery?
    @Published private(set) var rssi: Int?
    @Published private(set) var connectionNotice: String?
    @Published private(set) var linkDetail: String?
    @Published private(set) var ackDelay: TimeInterval?
    @Published private(set) var statistics = ProbeStatistics()
    @Published private(set) var keepDetail: String?
    @Published private(set) var currentSample: GuidanceSample?
    @Published private(set) var sampleStatistics = ProbeStatistics()
    @Published private(set) var sampleAckDelay: TimeInterval?
    @Published private(set) var sampleScreenStatus: String?
    @Published private(set) var canStopSamples = false
    @Published private(set) var canStopContinuous = false
    @Published private(set) var stopping = false
    @Published private(set) var logLines: [String] = []
    @Published private(set) var logFailed = false
    @Published var keepLocationAwake = true {
        didSet { updateLocation() }
    }
    @Published var keepScreenOn = true

    @Published private(set) var targetApp: ProbeApp = .turnBitMoto
    private static let rememberedKey = "bandProbePeripheral"
    private let bluetooth = BandBluetooth(manual: true)
    private let location = ProbeLocation()
    private let cipher = CommonCryptoAESBlockCipher()
    private let clock = ContinuousClock()
    private let origin = ContinuousClock().now
    private let log: ProbeLog
    private var credentials: BandKeychain.Credentials?
    private var peripheralID: UUID?
    private var transport: BandTransport?
    private var keys: SessionKeys?
    private var identity: ThirdPartyAppIdentity?
    private var requests: [ProbeApp: ThirdPartyAppIdentity] = [:]
    private var openingApp = false
    /// 一覧（20/0）の返事を待っている間の起動先
    private var launchAfterList: ProbeApp?
    private var deadline: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var incoming: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var writingProbe: UInt32?
    private var queue = BandSendQueue()
    private var nextNumber: UInt32 = 65_536
    private var writingSingle = false
    private var singleNumber: UInt16?
    private var singleSentAt: TimeInterval?
    private var requestedKeep: Bool?
    private var samplePlaybackActive = false
    private var sampleStopRequested = false
    private var sampleSignal: AsyncStream<Void>.Continuation?
    private var sampleKeepReply: Bool?
    private var samplePending: (sample: GuidanceSample, sequence: UInt16, sentAt: TimeInterval)?

    var logFileName: String? { log.fileName }
    var now: TimeInterval {
        let time = origin.duration(to: clock.now).components
        return Double(time.seconds) + Double(time.attoseconds) / 1e18
    }

    init() {
        log = ProbeLog(directory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
        logFailed = log.fileFailed
        bluetooth.rememberedID = UserDefaults.standard.string(forKey: Self.rememberedKey).flatMap(UUID.init(uuidString:))
        bluetooth.onDiscovery = { [weak self] result in self?.found(result) }
        bluetooth.onRSSI = { [weak self] value in self?.rssi = value }
        bluetooth.onLink = { [weak self] id, link in self?.connected(id, link: link) }
        bluetooth.onStatus = { [weak self] status in
            if case .failed(let reason) = status { self?.bluetoothFailed(reason) }
        }
        location.onUnavailable = { [weak self] in self?.record(.locationUnavailable) }
        checkKey()
    }

    func canBegin(_ stage: ProbeStage) -> Bool {
        guard !stopping, progress.canBegin(stage) else { return false }
        switch stage {
        case .key, .discovery: return transport == nil
        case .connection: return discovery != nil && transport == nil
        case .authentication: return transport != nil && keys == nil
        case .session: return keys != nil && identity == nil
        case .single, .continuous, .keep, .guidanceSamples: return identity != nil
        }
    }

    func checkKey() {
        guard let attempt = begin(.key) else { return }
        do {
            credentials = try BandKeychain.load()
            finish(attempt, failure: credentials == nil ? .noKey : nil)
        } catch {
            credentials = nil
            finish(attempt, failure: .keychain)
        }
    }

    func reportMiFitnessDevices(_ count: Int) {
        record(.miFitnessDevices(count))
    }

    func reportMiFitnessKeyCopied(_ name: String) {
        record(.miFitnessKeyCopied(name))
    }

    func reportMiFitnessImport(_ failure: MiFitnessKeyLoader.Failure) {
        record(.miFitnessFailed(failure))
    }

    func installKey(deviceName: String? = nil, _ read: () throws -> AuthKey) {
        guard let attempt = begin(.key) else { return }
        let key: AuthKey
        do { key = try read() }
        catch { finish(attempt, failure: .keyImport); return }
        do {
            if credentials?.key != key.bytes {
                UserDefaults.standard.removeObject(forKey: Self.rememberedKey)
                bluetooth.rememberedID = nil
            }
            let replacement = BandKeychain.Credentials(key: key.bytes, fingerprint: nil)
            try BandKeychain.save(replacement)
            closeLink()
            credentials = replacement
            finish(attempt)
            if let deviceName { record(.miFitnessSelected(deviceName)) }
        } catch {
            finish(attempt, failure: .keychain)
        }
    }

    func find() {
        guard let attempt = begin(.discovery) else { return }
        closeLink()
        discovery = nil
        rssi = nil
        linkDetail = nil
        connectionNotice = nil
        bluetooth.start()
        armTimeout(attempt, seconds: 16)
    }

    func connect() {
        guard let attempt = begin(.connection) else { return }
        bluetooth.connectDiscovered()
        armTimeout(attempt, seconds: 15)
    }

    func authenticate() {
        guard let transport, let credentials, let attempt = begin(.authentication) else { return }
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                let key = try AuthKey(bytes: credentials.key)
                let authenticator = BandAuthenticator(cipher: cipher)
                let result = try await authenticator.authenticate(authKey: key, transport: transport)
                guard progress.running == attempt else { return }
                keys = result.keys
                if let peripheralID {
                    bluetooth.rememberedID = peripheralID
                    UserDefaults.standard.set(peripheralID.uuidString, forKey: Self.rememberedKey)
                }
                finish(attempt)
                listen(transport, keys: result.keys)
            } catch {
                guard progress.running == attempt else { return }
                let failure: ProbeFailure
                switch error as? BandAuthenticationError {
                case .hmacMismatch?, .rejected?: failure = .wrongKey
                case .timeout?: failure = .noResponse
                default: failure = .authentication
                }
                finish(attempt, failure: failure)
                closeLink()
            }
        }
    }

    var canSelectApp: Bool { !stopping && progress.running == nil && identity == nil }

    func selectApp(_ app: ProbeApp) {
        guard canSelectApp else { return }
        targetApp = app
    }

    func openBandApp() {
        guard let attempt = begin(.session) else { return }
        armTimeout(attempt, seconds: 30)
        if let request = requests[targetApp] {
            operation = Task { [weak self] in await self?.accept(request, attempt: attempt) }
        } else {
            // バンドでアプリが開いていなければ、iPhone から起動する（20/4）。
            // 前につないだことがあれば覚えている指紋で、なければ一覧（20/0）から探す。
            let app = targetApp
            operation = Task { [weak self] in await self?.launch(app) }
        }
    }

    private func launch(_ app: ProbeApp) async {
        let pinned = app == .turnBitMoto ? credentials?.fingerprint : credentials?.appFingerprints?[app.rawValue]
        do {
            if let pinned {
                try await sendCommand(ThirdPartyAppCodec.launch(
                    identity: ThirdPartyAppIdentity(packageName: app.rawValue, fingerprint: pinned)), kind: .launch)
            } else {
                launchAfterList = app
                try await sendCommand(ThirdPartyAppCodec.listRequest(), kind: .listRequest)
            }
        } catch {
            // 送れなければ、手で開いたときの 20/6 を待つ（時間切れで失敗になる）
        }
    }

    func sendGuidance() {
        guard let identity, let attempt = begin(.single) else { return }
        ackDelay = nil
        queue.connected()
        queue.offer(BandGuidance(state: .guiding, maneuver: 7, distance: 350, road: "試験案内",
                                 remainingTime: 300, remainingDistance: 2400))
        let start = now
        guard let delivery = queue.take(now: start) else {
            finish(attempt, failure: .send)
            closeLink()
            return
        }
        singleNumber = delivery.sequence
        singleSentAt = start
        writingSingle = true
        armTimeout(attempt, seconds: 3)
        operation = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { writingSingle = false } }
            do {
                let content = try delivery.guidance.encoded(sequence: delivery.sequence, now: Date())
                try await sendMessage(content, identity: identity, kind: .guidance, number: UInt32(delivery.sequence))
            } catch {
                guard progress.running == attempt else { return }
                finish(attempt, failure: .send)
                closeLink()
            }
        }
    }

    func startContinuous() {
        guard let attempt = begin(.continuous) else { return }
        statistics = ProbeStatistics()
        canStopContinuous = true
        updateLocation()
        ticker = Task { [weak self] in
            while let self, progress.running == attempt, !Task.isCancelled {
                sendProbe(attempt)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stopContinuous() {
        guard let attempt = progress.running, attempt.stage == .continuous, ticker != nil else { return }
        ticker?.cancel()
        ticker = nil
        canStopContinuous = false
        updateLocation()
        if writingProbe == nil, statistics.missing == 0 { finishContinuous(attempt) }
        else { armTimeout(attempt, seconds: 3) }
    }

    func sendKeep() {
        guard let identity, let attempt = begin(.keep) else { return }
        let keep = keepScreenOn
        requestedKeep = keep
        keepDetail = nil
        armTimeout(attempt, seconds: 5)
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                try await sendKeepMessage(keep, identity: identity)
            } catch {
                guard progress.running == attempt else { return }
                finish(attempt, failure: .send)
                closeLink()
            }
        }
    }

    func sendSample(_ sample: GuidanceSample) {
        startSamples([sample], playback: false)
    }

    func playSamples() {
        startSamples(GuidanceSample.drive, playback: true)
    }

    func stopSamples() {
        guard canStopSamples else { return }
        sampleStopRequested = true
        canStopSamples = false
        sampleSignal?.yield(())
    }

    private func startSamples(_ frames: [GuidanceSample], playback: Bool) {
        guard let identity, let attempt = begin(.guidanceSamples) else { return }
        currentSample = nil
        sampleStatistics = ProbeStatistics()
        sampleAckDelay = nil
        sampleScreenStatus = nil
        // The diagnostic app gates brightness behind local stages 6 and 7.
        let sendPlaybackKeep = playback && targetApp == .turnBitMoto
        samplePlaybackActive = playback
        sampleStopRequested = false
        canStopSamples = playback
        queue.connected()
        requestedKeep = nil
        updateLocation()

        let (stream, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        sampleSignal = signal
        operation = Task { [weak self] in
            guard let self else { return }
            var events = stream.makeAsyncIterator()
            var failure: ProbeFailure?
            if sendPlaybackKeep {
                failure = await requestSampleKeep(true, identity: identity, events: &events)
            }
            if failure != .send, progress.running == attempt {
                let guidanceFailure = await streamSamples(frames, identity: identity, events: &events)
                failure = guidanceFailure ?? failure
            }
            guard progress.running == attempt else { return }
            canStopSamples = false
            if sendPlaybackKeep {
                let releaseFailure = await requestSampleKeep(false, identity: identity, events: &events)
                if failure != .send { failure = releaseFailure ?? failure }
            }
            guard progress.running == attempt else { return }
            resetSampleRun()
            updateLocation()
            queue.disconnected()
            finish(attempt, failure: failure)
            if failure == .send { closeLink() }
        }
    }

    private func streamSamples(_ frames: [GuidanceSample], identity: ThirdPartyAppIdentity,
                               events: inout AsyncStream<Void>.Iterator) async -> ProbeFailure? {
        let start = now
        let last = frames.count - 1
        var index = -1
        var arrivalVisibleUntil: TimeInterval?
        while !Task.isCancelled, !sampleStopRequested {
            let time = now
            if queue.expire(now: time), let pending = samplePending {
                record(.sample(pending.sample, sequence: pending.sequence, result: .timeout))
                samplePending = nil
            }
            let next = min(last, Int(time - start))
            if index != next {
                index = next
                queue.offer(frames[index].guidance)
            }
            if let delivery = queue.take(now: time) {
                let sample = frames[index]
                let number = UInt32(delivery.sequence)
                currentSample = sample
                sampleStatistics.send(number, at: time)
                samplePending = (sample, delivery.sequence, time)
                record(.sample(sample, sequence: delivery.sequence, result: .sent))
                do {
                    let content = try delivery.guidance.encoded(sequence: delivery.sequence, now: Date())
                    try await sendMessage(content, identity: identity, kind: .guidance, number: number)
                } catch {
                    if !Task.isCancelled { sampleStatistics.failedToSend(number) }
                    return .send
                }
                if index == last && samplePlaybackActive {
                    // The band switches to its probe screen on keep:false.
                    arrivalVisibleUntil = now + 3
                }
                continue
            }
            var wake = queue.nextWake() ?? .infinity
            if index < last {
                wake = min(wake, start + Double(index + 1))
            } else if let arrivalVisibleUntil, time < arrivalVisibleUntil {
                wake = min(wake, arrivalVisibleUntil)
            }
            if !wake.isFinite {
                return sampleStatistics.missing == 0 ? nil : .noResponse
            }
            await waitForSampleEvent(until: wake, events: &events)
        }
        return nil
    }

    private func requestSampleKeep(_ keep: Bool, identity: ThirdPartyAppIdentity,
                                   events: inout AsyncStream<Void>.Iterator) async -> ProbeFailure? {
        requestedKeep = keep
        sampleKeepReply = nil
        let action = keep ? "点灯" : "解除"
        sampleScreenStatus = "\(action)確認中"
        let failure: ProbeFailure?
        do {
            try await sendKeepMessage(keep, identity: identity)
            let limit = now + 5
            while sampleKeepReply == nil, now < limit, !Task.isCancelled, !(keep && sampleStopRequested) {
                await waitForSampleEvent(until: limit, events: &events)
            }
            switch sampleKeepReply {
            case true?: failure = nil
            case false?: failure = .keepRejected
            case nil: failure = keep && sampleStopRequested ? nil : .noResponse
            }
        } catch {
            failure = .send
        }
        guard !Task.isCancelled else { return .disconnected }
        requestedKeep = nil
        if sampleKeepReply != nil || failure != nil {
            sampleScreenStatus = failure.map { "\(action) · \($0.message)" } ?? "\(action) OK"
            record(.sampleKeep(keep, failure: failure))
        }
        return failure
    }

    private func waitForSampleEvent(until time: TimeInterval, events: inout AsyncStream<Void>.Iterator) async {
        guard let signal = sampleSignal else { return }
        let delay = max(0, time - now)
        let timer = Task {
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { signal.yield(()) }
        }
        defer { timer.cancel() }
        _ = await events.next()
    }

    private func resetSampleRun() {
        sampleSignal?.finish()
        sampleSignal = nil
        samplePending = nil
        sampleKeepReply = nil
        samplePlaybackActive = false
        sampleStopRequested = false
        canStopSamples = false
    }

    func disconnect() {
        guard !stopping else { return }
        stopping = true
        let releaseSampleScreen = samplePlaybackActive && targetApp == .turnBitMoto
        if let attempt = progress.running { finish(attempt, failure: .disconnected) }
        ticker?.cancel()
        ticker = nil
        canStopContinuous = false
        operation?.cancel()
        resetSampleRun()
        updateLocation()
        let endingIdentity = identity ?? (openingApp ? requests[targetApp] : nil)
        Task { [weak self] in
            guard let self else { return }
            if let identity = endingIdentity {
                if releaseSampleScreen { try? await sendKeepMessage(false, identity: identity) }
                try? await sendCommand(ThirdPartyAppCodec.status(identity: identity, connected: false),
                                       kind: .sessionStatus)
            }
            closeLink()
            progress.reset(from: .discovery)
            connectionNotice = nil
            linkDetail = nil
            ackDelay = nil
            keepDetail = nil
            statistics = ProbeStatistics()
            currentSample = nil
            sampleStatistics = ProbeStatistics()
            sampleAckDelay = nil
            sampleScreenStatus = nil
            record(.disconnected)
            stopping = false
        }
    }

    private func begin(_ stage: ProbeStage) -> ProbeProgress.Attempt? {
        guard canBegin(stage), let attempt = progress.begin(stage, at: now) else { return nil }
        record(.started(stage))
        return attempt
    }

    private func finish(_ attempt: ProbeProgress.Attempt, failure: ProbeFailure? = nil) {
        guard let elapsed = progress.finish(attempt, at: now, failure: failure) else { return }
        deadline?.cancel()
        deadline = nil
        if attempt.stage == .continuous {
            if failure != nil, let writingProbe { statistics.failedToSend(writingProbe) }
            record(.continuous(statistics))
        }
        record(.finished(attempt.stage, elapsed: elapsed, failure: failure))
    }

    private func armTimeout(_ attempt: ProbeProgress.Attempt, seconds: Int) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, progress.running == attempt else { return }
            if attempt.stage == .continuous {
                if writingProbe != nil {
                    finish(attempt, failure: .send)
                    closeLink()
                } else { finishContinuous(attempt) }
            } else {
                finish(attempt, failure: .noResponse)
                switch attempt.stage {
                case .discovery, .connection, .keep: closeLink()
                case .session where openingApp: closeLink()
                case .single:
                    if writingSingle { closeLink() }
                    else if !queue.expire(now: now) { queue.disconnected() }
                default: break
                }
            }
        }
    }

    private func found(_ result: BandBluetooth.Discovery) {
        guard let attempt = progress.running, attempt.stage == .discovery else { return }
        discovery = result
        rssi = result.rssi
        finish(attempt)
    }

    private func connected(_ id: UUID, link: BandGATTLink) {
        guard let attempt = progress.running, attempt.stage == .connection else { return }
        peripheralID = id
        transport = BandTransport(link: link)
        let write = link.writesWithResponse ? "応答あり" : "応答なし"
        linkDetail = "005E 購読済み / 005F \(write) / ATT MTU 推定 \(link.attMTUEstimate) / 書き込み上限 \(link.maximumWriteLength) B"
        finish(attempt)
    }

    private func bluetoothFailed(_ reason: String) {
        guard !stopping else { return }
        connectionNotice = reason
        if let attempt = progress.running { finish(attempt, failure: .bluetooth(reason)) }
        closeLink()
        record(.disconnected)
    }

    private func closeLink() {
        operation?.cancel()
        incoming?.cancel()
        ticker?.cancel()
        operation = nil
        incoming = nil
        ticker = nil
        canStopContinuous = false
        writingProbe = nil
        writingSingle = false
        openingApp = false
        resetSampleRun()
        updateLocation()
        queue.disconnected()
        if let transport { Task { await transport.close() } }
        transport = nil
        keys = nil
        identity = nil
        requests.removeAll()
        requestedKeep = nil
        peripheralID = nil
        discovery = nil
        bluetooth.stop()
    }

    private func listen(_ transport: BandTransport, keys: SessionKeys) {
        incoming = Task { [weak self] in
            do {
                for try await message in await transport.incoming() {
                    guard let self, !Task.isCancelled, self.transport === transport else { return }
                    try await consume(message, keys: keys)
                }
            } catch {
                // The stream and decoder can fail with raw protocol details. Report only the stage.
            }
            guard let self, !Task.isCancelled, self.transport === transport, !stopping else { return }
            bluetoothFailed("バンドとの通信が終了しました")
        }
    }

    private func consume(_ message: BandTransportMessage, keys: SessionKeys) async throws {
        guard !stopping, message.channel == 1, message.opcode == 2 else { return }
        let plain = try SessionCrypto.cryptCTR(message.body, key: keys.decryptKey, cipher: cipher)
        guard let command = try? BandCommand.decode(plain),
              let packet = try? ThirdPartyAppCodec.decode(command) else { return }
        switch packet {
        case .statusRequest(let incoming):
            guard let app = ProbeApp(rawValue: incoming.packageName) else { return }
            record(.command(.receive, .sessionRequest, bytes: plain.count))
            if identity == incoming {
                try await sendCommand(ThirdPartyAppCodec.status(identity: incoming, connected: true), kind: .sessionStatus)
            } else if identity == nil, !openingApp {
                requests[app] = incoming
                if app == targetApp, let attempt = progress.running, attempt.stage == .session {
                    await accept(incoming, attempt: attempt)
                }
            }
        case .wearMessage(let origin, let content):
            guard origin == identity, let reply = try? JSONDecoder().decode(Reply.self, from: content) else { return }
            handle(reply, bytes: plain.count)
        case .appList(let apps):
            record(.command(.receive, .appList, bytes: plain.count, number: UInt32(apps.count)))
            guard let app = launchAfterList else { return }
            launchAfterList = nil
            guard let found = apps.first(where: { $0.packageName == app.rawValue }) else { return }
            try await sendCommand(ThirdPartyAppCodec.launch(identity: found), kind: .launch)
        }
    }

    private func accept(_ request: ThirdPartyAppIdentity, attempt: ProbeProgress.Attempt) async {
        let app = targetApp
        guard !openingApp, progress.running == attempt, request.packageName == app.rawValue,
              var credentials else { return }
        openingApp = true
        defer { openingApp = false }
        do {
            let pinned = app == .turnBitMoto ? credentials.fingerprint : credentials.appFingerprints?[app.rawValue]
            if let fingerprint = pinned {
                guard SessionCrypto.constantTimeEqual(fingerprint, request.fingerprint) else {
                    try await sendCommand(ThirdPartyAppCodec.status(identity: request, connected: false), kind: .sessionStatus)
                    finish(attempt, failure: .fingerprint)
                    closeLink()
                    return
                }
            } else {
                if app == .turnBitMoto {
                    credentials.fingerprint = request.fingerprint
                } else {
                    var pins = credentials.appFingerprints ?? [:]
                    pins[app.rawValue] = request.fingerprint
                    credentials.appFingerprints = pins
                }
                do { try BandKeychain.save(credentials) }
                catch { finish(attempt, failure: .keychain); closeLink(); return }
                self.credentials = credentials
            }
            try await sendCommand(ThirdPartyAppCodec.status(identity: request, connected: true), kind: .sessionStatus)
            guard progress.running == attempt else { return }
            identity = request
            finish(attempt)
        } catch {
            guard progress.running == attempt else { return }
            finish(attempt, failure: .send)
            closeLink()
        }
    }

    private func sendProbe(_ attempt: ProbeProgress.Attempt) {
        guard let identity, writingProbe == nil else { return }
        let number = nextNumber
        nextNumber = number == UInt32.max ? 65_536 : number + 1
        writingProbe = number
        statistics.send(number, at: now)
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                let content = try JSONEncoder().encode(ProbeMessage(probe: number))
                try await sendMessage(content, identity: identity, kind: .probe, number: number)
                guard progress.running == attempt else { return }
                writingProbe = nil
                if ticker == nil, statistics.missing == 0 { finishContinuous(attempt) }
            } catch {
                guard progress.running == attempt else { return }
                finish(attempt, failure: .send)
                closeLink()
            }
        }
    }

    private func handle(_ reply: Reply, bytes: Int) {
        if let ack = reply.ack {
            let receivedAt = now
            guard let attempt = progress.running else { return }
            if attempt.stage == .single, let singleNumber, let singleSentAt,
               ack == UInt32(singleNumber), queue.acknowledge(singleNumber, now: receivedAt) {
                record(.command(.receive, .acknowledgement, bytes: bytes, number: ack))
                ackDelay = receivedAt - singleSentAt
                finish(attempt)
            } else if attempt.stage == .guidanceSamples, reply.t == nil, let pending = samplePending,
                      ack == UInt32(pending.sequence), queue.acknowledge(pending.sequence, now: receivedAt) {
                samplePending = nil
                let elapsed = receivedAt - pending.sentAt
                sampleStatistics.acknowledge(ack, at: receivedAt)
                sampleAckDelay = elapsed
                record(.command(.receive, .acknowledgement, bytes: bytes, number: ack))
                record(.sample(pending.sample, sequence: pending.sequence, result: .acknowledged(elapsed)))
                sampleSignal?.yield(())
            } else if attempt.stage == .continuous, reply.t != nil,
                      statistics.acknowledge(ack, at: receivedAt) {
                record(.command(.receive, .acknowledgement, bytes: bytes, number: ack))
                if ticker == nil, writingProbe == nil, statistics.missing == 0 { finishContinuous(attempt) }
            }
        } else if let keep = reply.keep, let ok = reply.ok {
            record(.command(.receive, .keepResult, bytes: bytes))
            guard let attempt = progress.running, keep == requestedKeep else { return }
            if attempt.stage == .guidanceSamples {
                sampleKeepReply = ok
                sampleSignal?.yield(())
                return
            }
            guard attempt.stage == .keep else { return }
            let action = keep ? "点灯" : "解除"
            let reason = reply.err == "setKeepScreenOn" ? " / API エラー" : ""
            keepDetail = ok ? "\(action) OK" : "\(action) NG\(reason)"
            finish(attempt, failure: ok ? nil : .keepRejected)
        }
    }

    private func finishContinuous(_ attempt: ProbeProgress.Attempt) {
        finish(attempt, failure: statistics.acknowledged == 0 ? .noResponse : nil)
    }

    private func updateLocation() {
        location.setRunning(keepLocationAwake && (canStopContinuous || samplePlaybackActive))
    }

    private func sendKeepMessage(_ keep: Bool, identity: ThirdPartyAppIdentity) async throws {
        let content = try JSONEncoder().encode(KeepMessage(keep: keep))
        try await sendMessage(content, identity: identity, kind: .keep)
    }

    private func sendMessage(_ content: Data, identity: ThirdPartyAppIdentity,
                             kind: ProbeLog.Command, number: UInt32? = nil) async throws {
        try await sendCommand(ThirdPartyAppCodec.phoneMessage(identity: identity, content: content),
                              kind: kind, number: number)
    }

    private func sendCommand(_ command: BandCommand, kind: ProbeLog.Command, number: UInt32? = nil) async throws {
        guard let keys, let transport else { throw ProbeFailure.disconnected }
        let plain = command.encode()
        let body = try SessionCrypto.cryptCTR(plain, key: keys.encryptKey, cipher: cipher)
        record(.command(.transmit, kind, bytes: plain.count, number: number))
        try await transport.send(channel: 1, opcode: 2, body: body)
    }

    private func record(_ event: ProbeLog.Event) {
        log.append(event)
        logLines = log.lines
        logFailed = log.fileFailed
    }

    private struct ProbeMessage: Encodable { let v = 1; let probe: UInt32 }
    private struct KeepMessage: Encodable { let v = 1; let keep: Bool }
    private struct Reply: Decodable {
        let ack: UInt32?
        let t: UInt64?
        let keep: Bool?
        let ok: Bool?
        let err: String?
    }
}
