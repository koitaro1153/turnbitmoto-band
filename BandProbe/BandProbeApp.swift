import SwiftUI
import UIKit
import UniformTypeIdentifiers
import TurnBitMotoBand

@main
@MainActor
struct BandProbeApp: App {
    @StateObject private var probe = ProbeController()

    var body: some Scene {
        WindowGroup { ProbeView(probe: probe) }
    }
}

@MainActor
private struct ProbeView: View {
    @ObservedObject var probe: ProbeController
    @State private var showingKey = false
    @State private var importing = false
    @State private var importingFolder = false
    @State private var folder: SelectedFolder?
    @State private var keyInput = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(ProbeStage.allCases) { stage in
                    Section("\(stage.rawValue)  \(stage.title)") {
                        controls(stage)
                        status(stage)
                        details(stage)
                        if stage == .guidanceSamples {
                            ForEach(GuidanceSample.examples) { sample in
                                Button(sample.title) { probe.sendSample(sample) }
                                    .disabled(!probe.canBegin(stage))
                            }
                        }
                    }
                }
                Section {
                    Button("全部切る", role: .destructive, action: probe.disconnect)
                        .disabled(probe.stopping)
                    if probe.stopping { ProgressView("切断中") }
                    if let notice = probe.connectionNotice { Text(notice) }
                }
                Section("記録") {
                    if let name = probe.logFileName { Text(name).font(.footnote) }
                    if probe.logFailed { Text("記録ファイルへの保存に失敗しました").foregroundStyle(.red) }
                    ForEach(Array(probe.logLines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("BandProbe")
            .sheet(isPresented: $showingKey, onDismiss: { keyInput = "" }) {
                NavigationStack {
                    Form {
                        SecureField("32 桁の16進文字列", text: $keyInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("保存") {
                            probe.installKey { try AuthKey(hex: keyInput) }
                            keyInput = ""
                            showingKey = false
                        }
                        .disabled(keyInput.isEmpty)
                    }
                    .navigationTitle("AuthKey")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("閉じる") { showingKey = false }
                        }
                    }
                }
            }
            .sheet(item: $folder) { selection in
                MiFitnessImportView(folder: selection.url, probe: probe)
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [importingFolder ? .folder : .plainText]) { result in
                if importingFolder {
                    switch result {
                    case .success(let url): folder = SelectedFolder(url: url)
                    case .failure: probe.reportMiFitnessImport(.unreadable)
                    }
                } else {
                    probe.installKey { try BandKeychain.importKey(from: result.get()) }
                }
            }
        }
    }

    @ViewBuilder
    private func controls(_ stage: ProbeStage) -> some View {
        switch stage {
        case .key:
            Button("鍵を貼る") { showingKey = true }.disabled(!probe.canBegin(stage))
            Button("ファイルから読む") {
                importingFolder = false
                importing = true
            }
            .disabled(!probe.canBegin(stage))
            Button("Mi Fitness のフォルダを選ぶ") {
                importingFolder = true
                importing = true
            }
            .disabled(!probe.canBegin(stage))
        case .discovery: button(stage, action: probe.find)
        case .connection: button(stage, action: probe.connect)
        case .authentication: button(stage, action: probe.authenticate)
        case .session:
            Picker("接続先", selection: Binding(get: { probe.targetApp }, set: { probe.selectApp($0) })) {
                ForEach(ProbeApp.allCases) { app in Text(app.name).tag(app) }
            }
            .disabled(!probe.canSelectApp)
            button(stage, action: probe.openBandApp)
            Text("バンドでアプリが開いていなければ、iPhone から起動します。").font(.footnote).foregroundStyle(.secondary)
        case .single: button(stage, action: probe.sendGuidance)
        case .continuous:
            if probe.progress.running?.stage == .continuous {
                Button("停止", action: probe.stopContinuous).disabled(!probe.canStopContinuous)
            } else {
                Button("開始", action: probe.startContinuous).disabled(!probe.canBegin(stage))
            }
            Toggle("位置情報で起こし続ける", isOn: $probe.keepLocationAwake)
        case .keep:
            Toggle("点灯を要求", isOn: $probe.keepScreenOn).disabled(!probe.canBegin(stage))
            Button("点灯・解除を送る", action: probe.sendKeep).disabled(!probe.canBegin(stage))
        case .guidanceSamples:
            if probe.canStopSamples {
                Button("停止", action: probe.stopSamples)
            } else {
                Button("走ったつもりで流す（再生）", action: probe.playSamples)
                    .disabled(!probe.canBegin(stage))
            }
        }
    }

    private func button(_ stage: ProbeStage, action: @escaping () -> Void) -> some View {
        Button(stage.title, action: action).disabled(!probe.canBegin(stage))
    }

    @ViewBuilder
    private func status(_ stage: ProbeStage) -> some View {
        switch probe.progress[stage] {
        case .waiting: Text("未実施").foregroundStyle(.secondary)
        case .running: ProgressView(stage == .continuous && !probe.canStopContinuous ? "残りの ack を待っています" : "実行中")
        case .success(let elapsed):
            Text(stage == .key ? "鍵あり · \(duration(elapsed))" : "成功 · \(duration(elapsed))")
        case .failure(let failure, let elapsed):
            Text("失敗 · \(failure.message) · \(duration(elapsed))").foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private func details(_ stage: ProbeStage) -> some View {
        Group {
            switch stage {
            case .discovery:
                if let found = probe.discovery {
                    Text("\(found.source.rawValue) / \(found.name ?? "名前不明")")
                    Text(probe.rssi.map { "RSSI \($0) dBm" } ?? "RSSI 未取得（接続時に測定）")
                }
            case .connection:
                if let detail = probe.linkDetail { Text(detail) }
            case .session:
                if probe.progress.running?.stage == .session {
                    Text(probe.targetApp == .guidanceTest
                         ? "バンドで案内テストを開き、段 5 まで進めてください"
                         : "バンドで TurnBitMoto を開いてください")
                }
            case .single:
                if let delay = probe.ackDelay { Text("ack まで \(milliseconds(delay))") }
            case .continuous:
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let stats = probe.statistics
                    VStack(alignment: .leading, spacing: 4) {
                        Text("送信 \(stats.sent) / ack \(stats.acknowledged) / 抜け・未応答 \(stats.missing)")
                        Text("平均 \(milliseconds(stats.averageDelay)) / 最大 \(milliseconds(stats.maximumDelay))")
                        Text("最後の ack から \(stats.secondsSinceLastAcknowledgement(at: probe.now).map(duration) ?? "—")")
                    }
                    .monospacedDigit()
                }
            case .keep:
                if let detail = probe.keepDetail { Text(detail) }
            case .guidanceSamples:
                if let sample = probe.currentSample {
                    let frame = sample.guidance
                    Text("\(guidanceState(frame.state)) · \(sample.title)（m=\(frame.maneuver)）")
                    Text("距離 \(frame.distance) m · 道の名前 \(frame.road.isEmpty ? "なし" : frame.road)")
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let stats = probe.sampleStatistics
                        let age = stats.secondsSinceLastAcknowledgement(at: probe.now)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("送信 \(stats.sent) / ack \(stats.acknowledged)")
                            Text("最後の ack から \(age.map(duration) ?? "—")")
                            Text("ack まで \(milliseconds(probe.sampleAckDelay))")
                        }
                        .monospacedDigit()
                    }
                }
                if let screenStatus = probe.sampleScreenStatus { Text(screenStatus) }
            case .key, .authentication: EmptyView()
            }
        }
        .font(.footnote)
    }

    private func guidanceState(_ state: BandGuidance.State) -> String {
        switch state {
        case .guiding: return "案内中"
        case .rerouting: return "再検索中"
        case .arrived: return "到着"
        case .idle: return "案内なし"
        }
    }

    private func duration(_ seconds: TimeInterval) -> String { String(format: "%.1f 秒", seconds) }
    private func milliseconds(_ seconds: TimeInterval?) -> String {
        seconds.map { String(format: "%.0f ms", $0 * 1000) } ?? "—"
    }
}

private struct SelectedFolder: Identifiable {
    let url: URL
    var id: URL { url }
}

@MainActor
private struct MiFitnessImportView: View {
    let folder: URL
    let probe: ProbeController
    @Environment(\.dismiss) private var dismiss
    @State private var devices: [MiFitnessKeyLoader.Device] = []
    @State private var failure: MiFitnessKeyLoader.Failure?
    @State private var copyDevice: MiFitnessKeyLoader.Device?
    @State private var confirmingCopy = false

    var body: some View {
        NavigationStack {
            List {
                if let failure {
                    Text(failure.localizedDescription)
                } else if devices.isEmpty {
                    ProgressView("登録情報を読み込み中")
                } else {
                    ForEach(devices.indices, id: \.self) { index in
                        let device = devices[index]
                        HStack {
                            Button {
                                probe.installKey(deviceName: device.name) { device.key }
                                dismiss()
                            } label: {
                                HStack {
                                    Text(device.name)
                                    Spacer()
                                    Text("•••• " + device.keySuffix).monospaced()
                                }
                                .contentShape(Rectangle())
                            }
                            Button("鍵をコピー") {
                                copyDevice = device
                                confirmingCopy = true
                            }
                            .accessibilityLabel("\(device.name) の鍵をコピー")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("保存する機器を選ぶ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .alert("鍵をコピーしますか？", isPresented: $confirmingCopy, presenting: copyDevice) { device in
            Button("キャンセル", role: .cancel) { copyDevice = nil }
            Button("鍵をコピー") {
                let hex = device.key.bytes.map { String(format: "%02x", $0) }.joined()
                UIPasteboard.general.setItems(
                    [[UTType.utf8PlainText.identifier: hex]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
                )
                probe.reportMiFitnessKeyCopied(device.name)
                copyDevice = nil
            }
        } message: { _ in
            Text("鍵は人に見せない・送らない。この iPhone だけで使え、60 秒で消えます。")
        }
        .task {
            let url = folder
            let result = await Task.detached(priority: .userInitiated) {
                Result { try MiFitnessKeyLoader.load(from: url) }
            }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let found):
                devices = found
                probe.reportMiFitnessDevices(found.count)
            case .failure(let error):
                let reason = error as? MiFitnessKeyLoader.Failure ?? .unreadable
                failure = reason
                probe.reportMiFitnessImport(reason)
            }
        }
    }
}
