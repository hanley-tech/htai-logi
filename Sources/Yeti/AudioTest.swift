import AVFoundation
import AudioToolbox
import Combine
import CoreAudio
import SwiftUI

struct VoiceSample {
    static let rate = 48000
    static let limit = 10 * rate
    var pcm = Data()
    var envelope = [Float]()
    var peak: Float = 0
    var highest: Float = 0
    var seconds: Double { Double(pcm.count) / Double(2 * Self.rate) }
    var full: Bool { pcm.count >= Self.limit * 2 }
    var clipped: Bool { highest >= 32767.0 / 32768.0 }
    static func db(_ value: Float) -> Float { 20 * log10(max(value, 0.000001)) }

    mutating func accept(_ samples: [Int16], recording: Bool) {
        let count = recording ? min(samples.count, Self.limit - pcm.count / 2) : samples.count
        guard count > 0 else { return }
        if recording { samples.withUnsafeBytes { pcm.append(contentsOf: $0.prefix(2 * count)) } }
        let magnitude = samples.prefix(count).reduce(UInt16(0)) { max($0, $1.magnitude) }
        peak = Float(magnitude) / 32768
        highest = max(highest, peak)
        envelope.append(peak)
        if envelope.count > 100 { envelope.removeFirst() }
    }

    // Bounded mono PCM remains in memory. Build a WAVE header only for playback.
    func wave() -> Data {
        var out = Data()
        func tag(_ name: String) { out.append(contentsOf: name.utf8) }
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) }
        }
        tag("RIFF")
        put(UInt32(36 + pcm.count))
        tag("WAVEfmt ")
        put(UInt32(16))
        put(UInt16(1))
        put(UInt16(1))
        put(UInt32(Self.rate))
        put(UInt32(Self.rate * 2))
        put(UInt16(2))
        put(UInt16(16))
        tag("data")
        put(UInt32(pcm.count))
        out.append(pcm)
        return out
    }
}

private struct VoiceError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
    static func check(_ result: OSStatus, _ operation: String) throws {
        if result != noErr { throw VoiceError("\(operation) failed (Core Audio \(result)).") }
    }
}

@MainActor private final class VoiceSession: ObservableObject {
    enum Mode { case idle, requesting, metering, recording, playing }
    @Published var mode = Mode.idle
    @Published var issue: String?
    @Published var sample = VoiceSample()
    private var queue: AudioQueueRef?
    private var player: AVAudioPlayer?
    private var token = UUID()
    private var lastBuffer = Date()
    private let inputThread = DispatchQueue(label: "htlogi.yeti.audio")

    private func deviceText(_ id: AudioDeviceID, _ key: AudioObjectPropertySelector) throws -> String {
        var property = AudioObjectPropertyAddress(
            mSelector: key, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var result: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: result))
        try VoiceError.check(
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, &result), "Read input identity")
        guard let result else { throw VoiceError("Missing input identity.") }
        return result.takeRetainedValue() as String
    }

    func begin(_ id: AudioDeviceID, record: Bool) {
        guard mode == .idle else { return }
        issue = nil
        mode = .requesting
        let request = UUID()
        token = request
        Task { [weak self] in
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard let self, self.token == request else { return }
            do {
                guard allowed else {
                    throw VoiceError("Allow HT Logi under System Settings → Privacy & Security → Microphone.")
                }
                try self.start(id, record: record, request: request)
            } catch { self.fail(error.localizedDescription) }
        }
    }

    private func start(_ id: AudioDeviceID, record: Bool, request: UUID) throws {
        guard try deviceText(id, kAudioObjectPropertyName) == "Yeti GX" else {
            throw VoiceError("The selected input is no longer a Yeti GX. Reconnect and refresh.")
        }
        let uid = try deviceText(id, kAudioDevicePropertyDeviceUID)
        var format = AudioStreamBasicDescription(
            mSampleRate: Double(VoiceSample.rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16,
            mReserved: 0)
        var input: AudioQueueRef?
        let status = AudioQueueNewInputWithDispatchQueue(&input, &format, 0, inputThread) {
            [weak self] q, buffer, _, _, _ in
            let length = Int(buffer.pointee.mAudioDataByteSize) / 2
            let bytes = buffer.pointee.mAudioData.assumingMemoryBound(to: Int16.self)
            let values = Array(UnsafeBufferPointer(start: bytes, count: length))
            let result = AudioQueueEnqueueBuffer(q, buffer, 0, nil)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.token == request else { return }
                guard result == noErr else {
                    self.fail("Input interrupted (Core Audio \(result)).")
                    return
                }
                guard !values.isEmpty else { return }
                self.lastBuffer = Date()
                self.sample.accept(values, recording: record)
                if record && self.sample.full { self.stop() }
            }
        }
        try VoiceError.check(status, "Create capture queue")
        guard let input else { throw VoiceError("No audio capture queue.") }
        queue = input
        let target = uid as CFString
        var reference = Unmanaged.passUnretained(target)
        var size = UInt32(MemoryLayout.size(ofValue: reference))
        let bind = withExtendedLifetime(target) {
            AudioQueueSetProperty(input, kAudioQueueProperty_CurrentDevice, &reference, size)
        }
        try VoiceError.check(bind, "Select Yeti GX")
        var actual: Unmanaged<CFString>?
        try VoiceError.check(
            AudioQueueGetProperty(input, kAudioQueueProperty_CurrentDevice, &actual, &size), "Check input")
        guard let actual, actual.takeRetainedValue() as String == uid else {
            throw VoiceError("The input route did not match the Yeti GX. Capture cancelled.")
        }
        for _ in 0..<4 {
            var buffer: AudioQueueBufferRef?
            try VoiceError.check(AudioQueueAllocateBuffer(input, 3840, &buffer), "Allocate input buffer")
            guard let buffer else { throw VoiceError("No input buffer.") }
            try VoiceError.check(AudioQueueEnqueueBuffer(input, buffer, 0, nil), "Prepare input")
        }
        try VoiceError.check(AudioQueueStart(input, nil), "Start Yeti GX")
        sample = VoiceSample()
        lastBuffer = Date()
        mode = record ? .recording : .metering
    }

    func tick() {
        if mode == .playing, player?.isPlaying != true { stop() }
        if queue != nil && Date().timeIntervalSince(lastBuffer) > 2 {
            fail("Yeti GX stopped sending audio. Check the USB connection.")
        }
    }

    func play() {
        guard mode == .idle, !sample.pcm.isEmpty else { return }
        issue = nil
        do {
            let p = try AVAudioPlayer(data: sample.wave())
            guard p.play() else { throw VoiceError("Playback could not start. Check the Mac output device.") }
            player = p
            mode = .playing
        } catch { fail(error.localizedDescription) }
    }

    private func fail(_ message: String) {
        stop()
        issue = message
        NSLog("Yeti GX audio: %@", message)
    }

    func stop(clear: Bool = false) {
        token = UUID()
        player?.stop()
        player = nil
        if let queue {
            let result = AudioQueueDispose(queue, true)
            self.queue = nil
            if result != noErr { issue = "Could not dispose input queue (Core Audio \(result))." }
        }
        mode = .idle
        if clear { sample = VoiceSample() }
    }
}

struct AudioTest: View {
    let deviceID: AudioDeviceID
    let muted: Bool
    @StateObject private var session = VoiceSession()
    private var sample: VoiceSample { session.sample }
    private var idle: Bool { session.mode == .idle }
    private func level(_ v: Float) -> String {
        v == 0 ? "−∞" : String(format: "%.1f", VoiceSample.db(v))
    }
    private var title: String {
        switch session.mode {
        case .idle: return sample.envelope.isEmpty ? "Input test" : "Test complete"
        case .metering: return "Live input"
        case .recording: return "Recording"
        case .playing: return "Playing test"
        case .requesting: return "Opening microphone…"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(title, systemImage: "waveform").font(.headline)
                Spacer()
                if !idle { Button("Stop") { session.stop() }.buttonStyle(.glass) }
            }
            if muted { Label("Yeti GX is muted", systemImage: "mic.slash").foregroundStyle(.orange) }
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(level(sample.peak)).font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(.mint)
                    Text("dBFS").foregroundStyle(.secondary)
                    Spacer()
                    Text("Peak  \(level(sample.highest)) dBFS").font(.callout)
                }
                Canvas { context, size in
                    let w = size.width / 60
                    let n = CGFloat((VoiceSample.db(sample.peak) + 60).rounded(.up))
                    for i in 0..<60 {
                        let color: Color = i < 48 ? .mint : i < 57 ? .orange : .red
                        let r = CGRect(x: CGFloat(i) * w, y: 0, width: w * 0.72, height: size.height)
                        context.fill(
                            Path(roundedRect: r, cornerRadius: 1),
                            with: .color(CGFloat(i) < n ? color : .white.opacity(0.1)))
                    }
                }.frame(height: 16)
                HStack {
                    Text("−60")
                    Spacer()
                    Text("−40")
                    Spacer()
                    Text("−20")
                    Spacer()
                    Text("0")
                }
                .font(.caption).foregroundStyle(.secondary)
                Canvas { context, size in
                    let step = size.width / 100
                    for (i, amplitude) in sample.envelope.enumerated() {
                        let h = max(2, CGFloat(sqrt(amplitude)) * size.height)
                        let x = CGFloat(i + 100 - sample.envelope.count) * step
                        let rect = CGRect(x: x, y: (size.height - h) / 2, width: step * 0.72, height: h)
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: 1),
                            with: .color(amplitude > 0.9999 ? .red : .mint))
                    }
                }.frame(height: 74).accessibilityLabel("Recent input peaks")
            }.padding(14).background(.white.opacity(0.05), in: .rect(cornerRadius: 14))
            if sample.clipped {
                Label(
                    "Signal hit full scale. Lower the gain and try again.", systemImage: "exclamationmark.triangle"
                ).foregroundStyle(.orange)
            }
            if !sample.pcm.isEmpty {
                HStack {
                    Text(String(format: "%.1f s", sample.seconds))
                    ProgressView(value: sample.seconds, total: 10).tint(.mint)
                    Text("10 s")
                }
            }
            if idle {
                if sample.pcm.isEmpty {
                    HStack {
                        Button("Start meter", systemImage: "waveform") { session.begin(deviceID, record: false) }
                            .buttonStyle(.glass)
                        Button("Record 10 s", systemImage: "record.circle") {
                            session.begin(deviceID, record: true)
                        }.buttonStyle(.glassProminent)
                    }.disabled(muted)
                } else {
                    HStack {
                        Button("Play", systemImage: "play.fill") { session.play() }.buttonStyle(.glassProminent)
                        Button("Clear", systemImage: "trash") { session.stop(clear: true) }.buttonStyle(.glass)
                    }
                }
            }
            if let issue = session.issue {
                Text(issue).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Text(
                "The meter keeps only peak levels. Test clips stay in memory until you clear them or leave this view. Playback uses your Mac’s current output."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in session.tick() }
        .onChange(of: deviceID) { _, _ in session.stop(clear: true) }
        .onDisappear { session.stop(clear: true) }
    }
}
