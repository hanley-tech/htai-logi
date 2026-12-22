import Combine
import IOKit.hid
import SwiftUI

// The unnumbered 13-byte report on 046d:c099's pointer interface has
// 16 buttons, signed little-endian X/Y, wheel, pan and five vendor bytes.
struct LabSample {
    static let buttons = [0, 1, 2, 3, 5]
    static let labels = ["Left", "Right", "Middle", "Back", "Forward"]
    static let duration = 10
    static let binsPerSecond = 4
    var bins = Array(repeating: 0, count: duration * binsPerSecond)
    var clicks = Array(repeating: 0, count: buttons.count)
    var wheel = [0, 0, 0, 0]
    var x = 0, y = 0, reports = 0
    var netX = 0, netY = 0
    var cpi: Int { Int((hypot(Double(netX), Double(netY)) * 0.254).rounded()) }
    var held = Set<Int>()
    var pulses = [Int: Double]()
    var elapsed = 0.0
    var completed: Int { min(bins.count, Int(elapsed * Double(Self.binsPerSecond))) }
    var peak: Int { (bins.prefix(completed).max() ?? 0) * Self.binsPerSecond }
    var displayed: Set<Int> {
        held.union(pulses.compactMap { $0.value > elapsed ? $0.key : nil })
    }

    mutating func ingest(_ bytes: UnsafeBufferPointer<UInt8>, at time: Double) {
        guard time >= 0, time < Double(Self.duration), bytes.count == 13 else { return }
        reports += 1
        let dx = Int(Int16(bitPattern: UInt16(bytes[2]) | UInt16(bytes[3]) << 8))
        let dy = Int(Int16(bitPattern: UInt16(bytes[4]) | UInt16(bytes[5]) << 8))
        if dx != 0 || dy != 0 {
            bins[Int(time * Double(Self.binsPerSecond))] += 1
            x += abs(dx)
            y += abs(dy)
            netX += dx
            netY += dy
        }
        for (bit, id) in Self.buttons.enumerated() {
            if bytes[0] & (1 << bit) == 0 {
                held.remove(id)
            } else if held.insert(id).inserted {
                clicks[bit] += 1
                pulses[id] = time + 0.14
            }
        }
        let vertical = Int(Int8(bitPattern: bytes[6]))
        let horizontal = Int(Int8(bitPattern: bytes[7]))
        wheel[0] += max(0, vertical)
        wheel[1] += max(0, -vertical)
        wheel[2] += max(0, -horizontal)
        wheel[3] += max(0, horizontal)
        if horizontal != 0 { pulses[horizontal < 0 ? 6 : 7] = time + 0.14 }
    }
}

// All callbacks are on the main run loop. Publish at 20 Hz, not once per USB packet.
final class LabSession: ObservableObject {
    @Published var frame = TwinFrame()
    private(set) var twin = TwinInput()
    private var monitor: Mouse?
    func clearTwin() {
        twin = TwinInput()
        frame = TwinFrame()
    }
    @Published var sample = LabSample()
    @Published var error: String?
    @Published var running = false
    @Published var countdown = 0
    private var raw = LabSample()
    private var device: IOHIDDevice?
    private var timer: Timer?
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 13)
    private var origin: UInt64 = 0
    private var secondsPerTick = 0.0

    deinit {
        close()
        buffer.deallocate()
    }

    func reset() {
        close()
        raw = LabSample()
        sample = raw
        countdown = 0
        error = nil
        running = false
    }

    func start(calibration: Bool, mirror: Bool = false) {
        reset()
        let manager = IOHIDManagerCreate(nil, 0)
        IOHIDManagerSetDeviceMatching(
            manager,
            [
                "VendorID": 0x046d, "ProductID": 0xc099, "PrimaryUsagePage": 1, "PrimaryUsage": 2,
            ] as CFDictionary)
        let matches = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        guard matches.count == 1, let mouse = matches.first else {
            error = "Found \(matches.count) matching pointer interfaces. Connect one wired G502 X."
            return
        }
        guard IOHIDDeviceGetProperty(mouse, "MaxInputReportSize" as CFString) as? Int == 13 else {
            error = "Unexpected G502 X report size. This test requires 13-byte pointer reports."
            return
        }
        let result = IOHIDDeviceOpen(mouse, 0)
        guard result == 0 else {
            error = String(
                format: "Pointer access failed (0x%08x). Check Input Monitoring access and reopen HT Logi.", result
            )
            return
        }
        device = mouse
        if mirror {
            do {
                let stream = try Mouse()
                monitor = stream
                try stream.beginButtons { [weak self] mask in
                    self?.twin.buttons(mask, at: ProcessInfo.processInfo.systemUptime)
                }
            } catch {
                self.error = error.localizedDescription
                close()
                return
            }
        }
        var scale = mach_timebase_info_data_t()
        mach_timebase_info(&scale)
        secondsPerTick = Double(scale.numer) / Double(scale.denom) / 1e9
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterRemovalCallback(
            mouse,
            { context, _, _ in
                guard let context else { return }
                let session = Unmanaged<LabSession>.fromOpaque(context).takeUnretainedValue()
                session.error = "Mouse disconnected. Reconnect and start a new test."
                session.stop()
            }, context)
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(
            mouse, buffer, 13,
            {
                context, status, _, _, id, bytes, length, time in
                guard let context else { return }
                let session = Unmanaged<LabSession>.fromOpaque(context).takeUnretainedValue()
                guard status == 0, length == 13, id == 0 else {
                    session.error = String(
                        format: "Unexpected pointer report (0x%08x, ID %u, %ld bytes).", status, id, length)
                    session.stop()
                    return
                }
                guard time >= session.origin else { return }
                if session.monitor != nil {
                    session.twin.pointer(
                        UnsafeBufferPointer(start: bytes, count: length), at: ProcessInfo.processInfo.systemUptime)
                    return
                }
                session.raw.ingest(
                    UnsafeBufferPointer(start: bytes, count: length),
                    at: Double(time - session.origin) * session.secondsPerTick)
            }, context)
        origin = mach_absolute_time() + UInt64((calibration ? 3.0 : 0.0) / secondsPerTick)
        countdown = calibration ? 3 : 0
        running = true
        IOHIDDeviceScheduleWithRunLoop(mouse, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let timer = Timer(timeInterval: mirror ? 1.0 / 60 : 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            if mirror {
                if self.twin.dirty { self.frame = self.twin.frame(at: ProcessInfo.processInfo.systemUptime) }
                return
            }
            self.update()
            if self.raw.completed == self.raw.bins.count {
                if self.raw.reports == 0 {
                    self.error = "No pointer reports received. Move the mouse during the test."
                }
                self.stop()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func update() {
        let now = mach_absolute_time()
        if now < origin {
            countdown = Int(ceil(Double(origin - now) * secondsPerTick))
            return
        }
        countdown = 0
        raw.elapsed = min(Double(LabSample.duration), Double(now - origin) * secondsPerTick)
        sample = raw
    }

    func stop() {
        guard running else { return }
        if monitor != nil {
            twin.held = []
            twin.deadlines = [:]
            frame = TwinFrame()
        } else {
            update()
        }
        countdown = 0
        close()
        running = false
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        if let monitor {
            do { try monitor.endButtons() } catch {
                self.error = error.localizedDescription
                NSLog("End button stream: %@", error.localizedDescription)
            }
            self.monitor = nil
        }
        guard let device else { return }
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterRemovalCallback(device, nil, nil)
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(device, buffer, 13, nil, nil)
        IOHIDDeviceClose(device, 0)
        self.device = nil
    }
}

struct Lab: View {
    @Binding var pressed: Set<Int>
    @State private var calibration = false
    @StateObject private var session = LabSession()
    private var sample: LabSample { session.sample }
    private var highlights: Set<Int> { session.running ? sample.displayed : [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Test", selection: $calibration) {
                Text("Motion & clicks").tag(false)
                Text("Measure CPI").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().disabled(session.running)
            .onChange(of: calibration) { _, _ in session.reset() }
            HStack {
                Text(calibration ? "10 cm pass" : "Motion test").font(.headline)
                Spacer()
                Button("Reset") { session.reset() }
                Button(session.running ? "Stop" : "Start 10s test") {
                    if session.running { session.stop() } else { session.start(calibration: calibration) }
                }.buttonStyle(.glassProminent).tint(.mint)
            }
            if calibration {
                Text(
                    "Mark 10 cm on the desk. Start, line up during the countdown, then slide once in a straight line without turning or lifting. Hold still at the end until time expires."
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if session.running {
                    Text(session.countdown > 0 ? "Get ready in \(session.countdown)…" : "Move 10 cm, then hold")
                        .font(.title3.bold()).foregroundStyle(.mint)
                } else if sample.completed == sample.bins.count && session.error == nil {
                    Text(sample.cpi == 0 ? "No net motion measured" : "Estimated \(String(sample.cpi)) CPI")
                        .font(.title2.bold()).foregroundStyle(.mint)
                }
            } else {
                Text(
                    "Move in fast circles, then click and scroll over the graph. Buttons still work normally during testing."
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let error = session.error {
                Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(sample.peak == 0 ? "—" : String(sample.peak))
                        .font(.system(size: 30, weight: .semibold, design: .rounded)).foregroundStyle(.mint)
                    Text("Hz peak").foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f / 10 s", sample.elapsed)).foregroundStyle(.secondary)
                }
                Canvas { context, size in
                    let step = size.width / CGFloat(sample.bins.count)
                    for row in 0...4 {
                        let y = size.height * CGFloat(row) / 4
                        context.fill(
                            Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                            with: .color(.white.opacity(0.1)))
                    }
                    for bin in 0..<sample.completed {
                        let rate = sample.bins[bin] * LabSample.binsPerSecond
                        let height = size.height * CGFloat(rate) / CGFloat(max(1000, sample.peak))
                        let rect = CGRect(
                            x: CGFloat(bin) * step, y: size.height - height, width: step * 0.77, height: height)
                        context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.mint))
                    }
                }.frame(height: 78).accessibilityLabel("Motion reports per quarter second")
                HStack {
                    Text("X  \(sample.x)")
                    Spacer()
                    Text("Y  \(sample.y)")
                    Spacer()
                    Text("\(sample.bins.reduce(0,+)) motion reports")
                }.font(.caption)
            }
            .padding(14).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            Text(
                "Peak counts motion reports in 250 ms windows. Pauses reduce the rate. X and Y show total travel in sensor counts."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if calibration {
                Text(
                    "CPI estimates counts per inch from net displacement. Compare with the current DPI setting. Any travel beyond the marks changes the result."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Divider()
                Text("Clicks").font(.headline)
                counters(LabSample.labels, sample.clicks, LabSample.buttons)
                Text("Wheel steps").font(.headline)
                counters(["Up", "Down", "Tilt left", "Tilt right"], sample.wheel, [-1, -1, 6, 7])
                Text(
                    "Counts USB actions. DPI and profile buttons are handled inside the mouse. Remapped buttons can send other actions."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .monospacedDigit()
        .onChange(of: highlights) { _, ids in pressed = ids }
        .onDisappear {
            session.stop()
            pressed = []
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            session.stop()
        }
    }

    private func counters(_ labels: [String], _ counts: [Int], _ ids: [Int]) -> some View {
        HStack(spacing: 5) {
            ForEach(labels.indices, id: \.self) { i in
                VStack(spacing: 5) {
                    Text(labels[i]).font(.caption).foregroundStyle(.secondary)
                    Text(String(counts[i])).font(.title3.bold()).foregroundStyle(
                        counts[i] == 0 ? Color.secondary : .mint)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(
                    highlights.contains(ids[i]) ? Color.mint.opacity(0.22) : .white.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }
}
