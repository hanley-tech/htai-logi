import Combine
import SwiftUI

@MainActor final class MicController: ObservableObject {
    @Published var live: YetiStatus?
    @Published var issue: String?
    @Published var busy = false
    @Published var draft: Float = 0
    @Published var editing = false
    private(set) var initial: Float?
    private var reading = false
    private let queue = DispatchQueue(label: "htlogi.yeti.control")

    func run(_ change: YetiChange? = nil, automatic: Bool = false) {
        guard !busy, !automatic || !reading else { return }
        let current = live
        if change != nil { busy = true }
        reading = true
        queue.async {
            let result = Result { () throws -> YetiStatus in
                if let change {
                    guard let current else { throw Failure("Reconnect the Yeti GX and refresh.") }
                    return try YetiAudio(id: current.id).apply(change)
                }
                if let current, automatic { return try YetiAudio(id: current.id).read() }
                return try YetiAudio.find().read()
            }
            DispatchQueue.main.async {
                self.reading = false
                if change == nil && self.busy { return }
                self.busy = false
                switch result {
                case .success(let status):
                    if self.live?.id != status.id { self.initial = status.db }
                    if !self.editing && self.draft != status.db { self.draft = status.db }
                    if self.live != status { self.live = status }
                    if !automatic { self.issue = nil }
                case .failure(let error):
                    if change == nil { self.live = nil }
                    self.issue = error.localizedDescription
                    NSLog("Yeti GX: %@", error.localizedDescription)
                }
            }
        }
    }
    func toggle() {
        if let live, live.muteWritable { run(.mute(!live.muted)) }
    }
}

struct DeviceSwitch: View {
    @Binding var microphone: Bool
    var body: some View {
        GlassSelector(
            selection: $microphone,
            options: [(false, "G502 X", "computermouse.fill"), (true, "Yeti GX", "mic.fill")]
        )
        .frame(width: 264)
    }
}

struct YetiPanel: View {
    @Binding var microphone: Bool
    @StateObject private var mic = MicController()
    @StateObject private var hardware = HardwareController()
    #if PREVIEW
        @State private var tab = Preview.tab
        @State private var white = Preview.tab == 1
        @State private var angle = Preview.tab % 3
    #else
        @State private var angle = 0
        @AppStorage("yetiWhite") private var white = false
        @State private var tab = 0
    #endif
    @State private var lighting = YetiDraft()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var previewLighting: YetiDraft? {
        guard tab == 2, mic.live != nil else { return nil }
        var preview = lighting
        preview.reduceMotion = reduceMotion || state != .key
        return preview
    }
    @AppStorage("detailedModels") private var detailed = false
    @State private var proposedRate: Double?
    @Environment(\.controlActiveState) private var state
    private let refresh = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()
    private let accent = Color(red: 0.34, green: 0.93, blue: 0.79)
    private func db(_ value: Float) -> String { String(format: "%.1f dB", value) }
    private func khz(_ rate: Double) -> String { String(format: "%g kHz", rate / 1000) }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                DeviceSwitch(microphone: $microphone)
                ModelPicker(detailed: $detailed)
                Spacer()
                Circle().fill(mic.live == nil ? Color.orange : accent).frame(width: 7, height: 7)
                Text(mic.live == nil ? "Unavailable" : "Connected")
                Button {
                    mic.run()
                    hardware.run()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh Yeti GX").buttonStyle(.glass).disabled(mic.busy)
            }.padding(.horizontal, 7)
            if tab != 0 && tab != 1, let error = hardware.message {
                Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let error = mic.issue {
                HStack {
                    Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Retry") {
                        mic.run()
                        hardware.run()
                    }.disabled(mic.busy)
                }.padding(8)
            }
            HStack(alignment: .top, spacing: 14) {
                stage
                VStack(spacing: 12) {
                    GlassSelector(
                        selection: $tab,
                        options: [
                            (0, "Input", "slider.horizontal.3"), (1, "Test", "waveform"),
                            (2, "Lights", "lightbulb"), (3, "Device", "cpu"),
                        ])
                    ScrollView {
                        VStack(spacing: 12) {
                            if let live = mic.live {
                                switch tab {
                                case 1:
                                    AudioTest(deviceID: live.id, muted: live.muted || hardware.live?.muted == true)
                                        .id(live.id).module()
                                    hardwareControls
                                case 2: YetiLighting(connection: hardware.connection, draft: $lighting).module()
                                case 3: device(live)
                                default:
                                    hardwareControls
                                    gain(live)
                                    format(live)
                                }
                            } else {
                                ContentUnavailableView(
                                    "Yeti GX unavailable", systemImage: "mic.slash",
                                    description: Text("Connect the microphone over USB, then refresh."))
                            }
                        }.padding(2)
                    }
                }.frame(minWidth: 415, maxWidth: 510)
            }
        }.padding(18).frame(minWidth: 850, minHeight: 590)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.075, green: 0.16, blue: 0.19), Color(red: 0.065, green: 0.073, blue: 0.106),
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .tint(accent).preferredColorScheme(.dark)
            .onAppear {
                mic.run()
                hardware.run()
            }
            .onDisappear { hardware.stop() }
            .onChange(of: mic.live?.id) { old, new in
                if old != nil && new == nil { hardware.stop() }
            }
            .onChange(of: tab) { _, _ in
                mic.editing = false
                hardware.editing = false
            }
            .onReceive(refresh) { _ in
                if state == .key && mic.live != nil {
                    mic.run(automatic: true)
                    if hardware.live != nil || hardware.awaitingReply { hardware.run(automatic: true) }
                }
            }
            .alert(
                "Change Yeti GX sample rate?",
                isPresented: Binding(get: { proposedRate != nil }, set: { if !$0 { proposedRate = nil } }),
                presenting: proposedRate
            ) { value in
                Button("Set \(khz(value))") { mic.run(.rate(value)) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This changes the microphone format for all apps on this Mac.")
            }
    }

    private var stage: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                HStack {
                    GlassSelector(
                        selection: $angle, options: [(0, "3D", "cube"), (1, "Controls", nil), (2, "Back", nil)]
                    )
                    .frame(maxWidth: 260)
                    Spacer(minLength: 6)
                    ForEach([false, true], id: \.self) { finish in
                        Button {
                            white = finish
                        } label: {
                            Circle().fill(finish ? Color.white : Color.black)
                                .frame(width: 20, height: 20).overlay(Circle().stroke(.white.opacity(0.4)))
                                .padding(3)
                                .overlay(Circle().stroke(white == finish ? accent : .clear, lineWidth: 2))
                                .frame(width: 30, height: 32).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(finish ? "White microphone" : "Black microphone")
                            .accessibilityAddTraits(white == finish ? .isSelected : [])
                    }
                }.padding(.horizontal, 16).padding(.top, 14)
                YetiModel(
                    muted: hardware.live?.muted == true, gain: hardware.draft / 100, angle: angle, white: white,
                    locked: hardware.live?.locked == true, inUse: mic.live?.inUse == true, detailed: detailed,
                    lighting: previewLighting
                ) {
                    if let value = hardware.live, !hardware.awaitingReply { hardware.run(.mute(!value.muted)) }
                }.id([white, detailed]).frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("Drag to rotate  ·  Click the mute button to toggle").foregroundStyle(.secondary).padding(
                    .bottom, 16)
            }.background(
                RadialGradient(
                    colors: [
                        Color(red: 0.28, green: 0.39, blue: 0.46), Color(red: 0.085, green: 0.13, blue: 0.17),
                    ], center: .center, startRadius: 0, endRadius: 285)
            )
            .clipShape(.rect(cornerRadius: 24)).overlay(
                RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.1)))
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        hardware.awaitingReply
                            ? "Checking mute status"
                            : (hardware.live.map { $0.muted ? "Mic muted" : "Mic unmuted" }
                                ?? "Hardware unavailable")
                    ).font(.headline)
                    Text(
                        mic.live.map {
                            $0.muted ? "Mac input muted" : ($0.inUse ? "In use by an app" : "Input idle")
                        } ?? "No input"
                    ).foregroundStyle(.secondary)
                }
                Spacer()
                Button(
                    hardware.live?.muted == true ? "Unmute mic" : "Mute mic",
                    systemImage: hardware.live?.muted == true ? "mic.fill" : "mic.slash.fill"
                ) {
                    if let value = hardware.live, !hardware.awaitingReply { hardware.run(.mute(!value.muted)) }
                }.buttonStyle(.glassProminent).tint(hardware.live?.muted == true ? .orange : accent)
                    .disabled(hardware.busy || hardware.live == nil || hardware.awaitingReply)
            }.module()
        }
    }

    @ViewBuilder private var hardwareControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let value = hardware.live {
                HStack {
                    Text(hardware.awaitingReply ? "Last known gain" : "Microphone gain").font(.headline)
                    Spacer()
                    Label(
                        value.locked ? "Locked" : "Wheel", systemImage: value.locked ? "lock.fill" : "dial.medium"
                    )
                    .foregroundStyle(value.locked ? Color.cyan : Color.secondary)
                }
                HStack {
                    Text("\(Int(hardware.draft))%").font(.system(size: 38, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    ForEach([-1, 1], id: \.self) { n in
                        let next = Int(value.gain) + n
                        Button(n < 0 ? "−1" : "+1") { hardware.run(.gain(UInt8(next))) }
                            .disabled(value.locked || !(0...100).contains(next))
                    }
                }
                Slider(value: $hardware.draft, in: 0...100, step: 1) { editing in
                    hardware.editing = editing
                    if !editing { hardware.run(.gain(UInt8(hardware.draft))) }
                }.accessibilityLabel("Yeti GX hardware gain").disabled(value.locked)
                Divider()
                Toggle("Smart Audio Lock", isOn: Binding(get: { value.locked }, set: { hardware.run(.lock($0)) }))
                    .toggleStyle(.switch)
                Text("Locks the gain wheel and applies onboard processing to control loud peaks.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let error = hardware.message {
                Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                if !hardware.awaitingReply { Button("Refresh hardware") { hardware.run() } }
            }
        }.module().disabled(hardware.busy || hardware.awaitingReply)
    }

    private func gain(_ live: YetiStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mac input level").font(.headline)
                Spacer()
                if let initial = mic.initial {
                    Button("Restore \(db(initial))") { mic.run(.gain(initial)) }
                        .buttonStyle(.plain).foregroundStyle(accent).disabled(initial == live.db)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(db(mic.draft)).font(.system(size: 36, weight: .semibold, design: .rounded)).monospacedDigit()
                Spacer()
                Text(String(format: "%.0f%%", live.gain * 100)).font(.title3).foregroundStyle(.secondary)
            }
            Slider(value: $mic.draft, in: live.limits, step: 1) { editing in
                mic.editing = editing
                if !editing { mic.run(.gain(mic.draft)) }
            }.accessibilityLabel("Input gain in decibels")
            HStack {
                Text(db(live.limits.lowerBound))
                Spacer()
                Text(db(live.limits.upperBound))
            }.font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach([-1, 1], id: \.self) { n in
                    Button(n < 0 ? "−1 dB" : "+1 dB") { mic.run(.gain(live.db + Float(n))) }
                        .disabled(!live.limits.contains(live.db + Float(n)))
                }
                Spacer()
                Button(live.muted ? "Unmute Mac input" : "Mute Mac input") { mic.toggle() }.disabled(
                    !live.muteWritable)
            }
        }.module().disabled(mic.busy || !live.gainWritable)
    }

    private func format(_ live: YetiStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sample rate").font(.headline)
                Spacer()
                Text("Mono").foregroundStyle(.secondary)
            }
            HStack {
                ForEach(live.rates, id: \.self) { rate in
                    Button {
                        proposedRate = rate
                    } label: {
                        Text(khz(rate)).fontWeight(.medium).frame(maxWidth: .infinity, minHeight: 33)
                            .foregroundStyle(live.rate == rate ? accent : .white)
                            .background(
                                live.rate == rate ? accent.opacity(0.17) : .white.opacity(0.07),
                                in: .rect(cornerRadius: 10))
                    }.buttonStyle(.plain).disabled(
                        rate == live.rate || !live.rateWritable || mic.busy || live.inUse)
                }
            }
            Text(
                live.inUse
                    ? "Stop active audio inputs before changing the rate."
                    : "Match the rate to your recording project."
            ).foregroundStyle(.secondary)
        }.module()
    }

    private var lockGuide: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Smart Audio Lock", systemImage: "lock").font(.headline)
            Text(
                "Press the gain wheel on the microphone to lock the level and enable onboard processing. A cyan wheel means it’s locked. Press again to unlock."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Link(
                "Logitech’s wheel guide",
                destination: URL(string: "https://support.logi.com/hc/en-us/articles/16335666077207")!)
        }.module()
    }

    @ViewBuilder private func device(_ live: YetiStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Yeti GX").font(.headline)
            LabeledContent("Firmware", value: hardware.firmware ?? "—")
            LabeledContent("USB", value: "046D : 0AFC")
            LabeledContent("Default Mac input", value: live.isDefault ? "Yes" : "No")
            LabeledContent("Current format", value: "Mono · \(khz(live.rate))")
            LabeledContent(
                "Mac level range", value: "\(db(live.limits.lowerBound)) to \(db(live.limits.upperBound))")
            LabeledContent("Mac level", value: db(live.db))
            LabeledContent("Mac mute", value: live.muted ? "On" : "Off")
        }.module()
        lockGuide
        VStack(alignment: .leading, spacing: 9) {
            Text("Blue VO!CE & firmware").font(.headline)
            Text(
                "Use G HUB for Logitech’s voice effects and firmware updates. Audio tests here play back the signal macOS receives."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Link(
                "Logitech’s compatibility guide",
                destination: URL(string: "https://support.logi.com/hc/en-nz/articles/16336299275031")!)
        }.module()
    }
}
