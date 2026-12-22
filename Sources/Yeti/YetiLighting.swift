import IOKit.hid
import SwiftUI

private struct YetiError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// Serialize commands on YetiHID.queue. Deliver reports on an independent queue:
// GCD may move successive polling tasks between different worker threads.
private final class YetiInbox {
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    let events = DispatchQueue(label: "htlogi.yeti.reports", qos: .userInitiated)
    var receive: ((UnsafeBufferPointer<UInt8>) -> Void)?
    deinit { buffer.deallocate() }
}

final class YetiHID {
    static let queue = DispatchQueue(label: "htlogi.yeti.hid", qos: .userInitiated)
    private let device: IOHIDDevice
    private let inbox = YetiInbox()
    private var features: [UInt16: UInt8] = [:]
    private var softwareID: UInt8 = 6

    init() throws {
        let manager = IOHIDManagerCreate(nil, 0)
        IOHIDManagerSetDeviceMatching(manager, ["VendorID": 0x046d, "ProductID": 0x0afc] as CFDictionary)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        let matches = devices.filter {
            IOHIDDeviceGetProperty($0, "MaxOutputReportSize" as CFString) as? Int == 64
        }
        guard matches.count == 1, let d = matches.first else {
            throw YetiError("Found \(matches.count) Yeti GX control interfaces. Connect one Yeti GX and refresh.")
        }
        device = d
        let result = IOHIDDeviceOpen(d, 0)
        guard result == 0 else {
            throw YetiError(String(format: "Cannot open Yeti GX (0x%08x). Check Input Monitoring.", result))
        }
        IOHIDDeviceSetDispatchQueue(d, inbox.events)
        IOHIDDeviceRegisterInputReportCallback(
            d, inbox.buffer, 64,
            { context, status, _, _, _, data, length in
                guard status == 0, length >= 7, data[1] == 255, let context else { return }
                let inbox = Unmanaged<YetiInbox>.fromOpaque(context).takeUnretainedValue()
                inbox.receive?(UnsafeBufferPointer(start: data, count: length))
            }, Unmanaged.passUnretained(inbox).toOpaque())
        // Keep the callback's context and buffer alive through the last queued event.
        IOHIDDeviceSetCancelHandler(d) { [inbox] in
            _ = withExtendedLifetime(inbox) { IOHIDDeviceClose(d, 0) }
        }
        IOHIDDeviceActivate(d)
    }
    deinit { IOHIDDeviceCancel(device) }

    @discardableResult
    func ask(_ index: UInt8, _ fn: UInt8, _ params: [UInt8] = []) throws -> [UInt8] {
        guard params.count <= 16, fn < 16 else { throw YetiError("Invalid HID++ request.") }
        let command = fn << 4 | softwareID
        softwareID = softwareID == 9 ? 6 : softwareID + 1
        let isField = index == features[0x8370] && fn == 2 && (2...3).contains(params.count)
        let label = String(format: "Yeti HID++ %02X/%X", index, fn) + (isField ? " field \(params[1])" : "")
        let done = DispatchSemaphore(value: 0)
        var reply = [UInt8]()
        inbox.events.sync {
            inbox.receive = { data in
                guard reply.isEmpty else { return }
                let failure = data[2] == 255 && data[3] == index && data[4] == command
                let match = data[2] == index && data[3] == command
                guard failure || (match && (!isField || (data[4] == params[0] && data[5] == params[1]))) else {
                    return
                }
                reply = Array(data)
                done.signal()
            }
        }
        // 0x8370 reads use the short report defined by the GX descriptor.
        let id: UInt8 = isField ? 0x10 : 0x11
        let capacity = isField ? 3 : 16
        let request = [id, 255, index, command] + params + [UInt8](repeating: 0, count: capacity - params.count)
        let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(id), request, request.count)
        if result == 0 { _ = done.wait(timeout: .now() + 0.8) }
        inbox.events.sync { inbox.receive = nil }
        guard result == 0 else { throw YetiError(String(format: "%@ send failed (0x%08x).", label, result)) }
        guard !reply.isEmpty else { throw YetiTimeout(label: label) }
        if reply[2] == 255 { throw YetiError("\(label) rejected by microphone (\(reply[5])).") }
        return Array(reply.dropFirst(4))
    }

    func index(_ id: UInt16) throws -> UInt8 {
        if let existing = features[id] { return existing }
        let value = try ask(0, 0, [UInt8(id >> 8), UInt8(truncatingIfNeeded: id)])[0]
        guard value != 0 else { throw YetiError(String(format: "Missing HID++ feature %04X", id)) }
        features[id] = value
        return value
    }
}

struct YetiTimeout: LocalizedError {
    let label: String
    var errorDescription: String? { "\(label) received no reply within 800 ms." }
}

// Owned by the microphone view. Access only from YetiHID.queue.
final class YetiConnection: @unchecked Sendable {
    private var device: YetiHID?
    func link() throws -> YetiHID {
        dispatchPrecondition(condition: .onQueue(YetiHID.queue))
        if let device { return device }
        let new = try YetiHID()
        device = new
        return new
    }
    func close() {
        dispatchPrecondition(condition: .onQueue(YetiHID.queue))
        device = nil
    }
}

// 0x8071: negotiate the actual effect index from the microphone before claiming
// lighting. Layouts follow Solaar's RGBEffectsInfo and rgb_power.py. Avoid
// NvConfig, boot effects, and audio LEDs entirely.
enum YetiEffect: String, CaseIterable {
    case solid = "Solid"
    case breathe = "Breathe"
    case cycle = "Cycle"
    case wave = "Wave"
    var cluster: UInt8 { self == .wave ? 1 : 0 }
    var identifier: UInt8 {
        switch self {
        case .solid: return 1
        case .breathe: return 10
        case .cycle: return 21
        case .wave: return 22
        }
    }

    func command(index: UInt8, rgb: [UInt8], period: UInt16, brightness: UInt8) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 10)
        if self == .solid || self == .breathe {
            for i in 0..<3 {
                p[i] = self == .solid ? UInt8(Int(rgb[i]) * Int(brightness) / 100) : rgb[i]
            }
        }
        if self != .solid {
            let offset = self == .breathe ? 3 : 6
            p[offset] = UInt8(period >> 8)
            p[offset + 1] = UInt8(truncatingIfNeeded: period)
            if self != .breathe { p[1] = 255 }
            p[self == .breathe ? 6 : 8] = brightness
        }
        return [cluster, index] + p + [1]
    }

    func resolve(_ mic: YetiHID, feature: UInt8) throws -> UInt8 {
        let info = try mic.ask(feature, 0, [255, 255, 0])
        guard info.starts(with: [255, 255, 2]) else {
            throw YetiError("Unexpected lighting layout on this Yeti GX.")
        }
        let zone = try mic.ask(feature, 0, [cluster, 255, 0])
        guard zone.count >= 5, zone.starts(with: [cluster, 255, 0, cluster == 0 ? 1 : 255]), zone[4] <= 16 else {
            throw YetiError("The microphone reported an unfamiliar RGB zone.")
        }
        for i in 0..<zone[4] {
            if try mic.ask(feature, 0, [cluster, i, 0]).starts(with: [cluster, i, 0, identifier]) { return i }
        }
        throw YetiError("This Yeti GX did not advertise the \(rawValue) effect.")
    }
}

struct YetiDraft: Equatable {
    var effect = YetiEffect.solid
    var color = Color.mint
    var brightness = 100.0
    var seconds = 3.0
    var reduceMotion = false
    var animates: Bool { !reduceMotion && brightness > 0 && effect != .solid }

    func shade(phase: Double, base: NSColor?) -> NSColor {
        let level = brightness / 100
        if effect == .cycle || effect == .wave {
            return NSColor(hue: phase - floor(phase), saturation: 1, brightness: level, alpha: 1)
        }
        let intensity = effect == .breathe ? level * (1 + cos(2 * .pi * phase)) / 2 : level
        guard let base else { return .clear }
        return NSColor(
            srgbRed: base.redComponent * intensity, green: base.greenComponent * intensity,
            blue: base.blueComponent * intensity, alpha: 1)
    }
}

struct YetiLighting: View {
    let connection: YetiConnection
    @Binding var draft: YetiDraft
    @State private var busy = false
    @State private var result = ""
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Yeti GX lighting", systemImage: "lightbulb.max").font(.headline)
            Picker("Effect", selection: $draft.effect) {
                ForEach(YetiEffect.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            if draft.effect == .solid || draft.effect == .breathe {
                ColorPicker("Light color", selection: $draft.color, supportsOpacity: false)
                HStack(spacing: 12) {
                    ForEach([Color.mint, .cyan, .blue, .purple, .pink, .orange, .white], id: \.self) { tint in
                        Button {
                            draft.color = tint
                        } label: {
                            Circle().fill(tint).frame(width: 24, height: 24)
                                .overlay(
                                    Circle().stroke(.white.opacity(draft.color == tint ? 0.95 : 0), lineWidth: 2)
                                        .padding(-4))
                        }.buttonStyle(.plain).accessibilityLabel(Text(tint.description))
                    }
                }
            }
            HStack {
                Text("Brightness")
                Spacer()
                Text("\(Int(draft.brightness))%").monospacedDigit()
            }
            Slider(value: $draft.brightness, in: 0...100, step: 1).accessibilityLabel("Brightness")
            if draft.effect != .solid {
                HStack {
                    Text("Cycle length")
                    Spacer()
                    Text(String(format: "%.1f s", draft.seconds)).monospacedDigit()
                }
                Slider(value: $draft.seconds, in: 1...10, step: 0.5).accessibilityLabel("Cycle length")
            }
            HStack {
                Button("Apply effect") { send(release: false) }.buttonStyle(.glassProminent)
                Button("Release control") { send(release: true) }.buttonStyle(.glass)
            }
            if !result.isEmpty {
                Text(result).foregroundStyle(failed ? Color.orange : .mint).fixedSize(
                    horizontal: false, vertical: true)
            }
            Divider()
            Text(
                "The ring previews your choices. Apply sends them to the microphone. Release returns control to firmware. G HUB can override changes. The microphone does not report its current colors."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.disabled(busy)
    }

    private func send(release: Bool) {
        guard let c = NSColor(draft.color).usingColorSpace(.sRGB) else {
            failed = true
            result = "Choose a color in the sRGB color space."
            return
        }
        let rgb = [c.redComponent, c.greenComponent, c.blueComponent].map {
            UInt8(clamping: Int(($0 * 255).rounded()))
        }
        let choice = draft.effect
        let period = UInt16((draft.seconds * 1000).rounded())
        let level = UInt8(draft.brightness)
        busy = true
        result = ""
        YetiHID.queue.async {
            let response = Result {
                let mic = try connection.link()
                let f = try mic.index(0x8071)
                if release {
                    try mic.ask(f, 5, [1, 0, 0])
                    return "Microphone acknowledged release."
                }
                let index = try choice.resolve(mic, feature: f)
                let payload = choice.command(index: index, rgb: rgb, period: period, brightness: level)
                try mic.ask(f, 5, [1, 3, 4])
                try mic.ask(f, 1, payload)
                return "Microphone acknowledged \(choice.rawValue) at \(level)%."
            }
            DispatchQueue.main.async {
                busy = false
                switch response {
                case .success(let note):
                    failed = false
                    result = note
                case .failure(let error):
                    failed = true
                    result = error.localizedDescription + " Use Release control to relinquish lighting."
                    NSLog("Yeti GX lighting: %@", error.localizedDescription)
                }
            }
        }
    }
}
