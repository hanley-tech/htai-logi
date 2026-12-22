import Combine
import SwiftUI

// Button indices match the wired G502 X 0x8110 bit order. Wheels use
// signed relative reports on the pointer interface, independent of buttons.
struct TwinFrame: Equatable {
    var down: Set<Int> = []
    var scroll = 0
    var direction = 0
    var label = ""
}

struct TwinInput {
    var held = Set<Int>()
    var counts = Array(repeating: 0, count: 11)
    var deadlines = [Int: Double]()
    var up = 0, down = 0, x = 0, y = 0
    var last = ""
    var direction = 0
    var wheelUntil = 0.0
    var trail = [CGPoint.zero]
    var dirty = false

    mutating func buttons(_ mask: UInt16, at now: Double) {
        for i in 0..<11 {
            if mask & (1 << i) == 0 {
                held.remove(i)
            } else if held.insert(i).inserted {
                deadlines[i] = now + 0.12
                counts[i] += 1
                last = Table.names[i]
            }
        }
        dirty = true
    }

    mutating func pointer(_ bytes: UnsafeBufferPointer<UInt8>, at now: Double) {
        let dx = Int(Int16(bitPattern: UInt16(bytes[2]) | UInt16(bytes[3]) << 8))
        let dy = Int(Int16(bitPattern: UInt16(bytes[4]) | UInt16(bytes[5]) << 8))
        x += dx
        y += dy
        let steps = Int(Int8(bitPattern: bytes[6]))
        if steps != 0 {
            up += max(0, steps)
            down += max(0, -steps)
            direction = steps.signum()
            wheelUntil = now + 0.15
            last = steps > 0 ? "Scroll up" : "Scroll down"
        }
        dirty = true
    }

    mutating func frame(at now: Double) -> TwinFrame {
        deadlines = deadlines.filter { $0.value > now }
        if wheelUntil <= now { direction = 0 }
        let lit = held.union(deadlines.keys)
        let point = CGPoint(x: x, y: y)
        if trail.last != point {
            trail.append(point)
            if trail.count > 90 { trail.removeFirst() }
        }
        dirty = !deadlines.isEmpty || direction != 0
        return TwinFrame(
            down: lit, scroll: up - down, direction: direction,
            label: held.isEmpty ? last : held.sorted().map { Table.names[$0] }.joined(separator: " + "))
    }
}

enum MirrorMode {
    case highlights, rotate, measurements
}

struct TestPage: View {
    @Binding var frame: TwinFrame
    @Binding var timed: Set<Int>
    @Binding var mode: MirrorMode
    private var live: Bool { mode != .measurements }
    private var shouldListen: Bool { mode == .highlights && state == .key }
    @StateObject private var session = LabSession()
    @Environment(\.controlActiveState) private var state
    var body: some View {
        VStack(spacing: 14) {
            Picker(
                "Test mode", selection: Binding(get: { live }, set: { mode = $0 ? .highlights : .measurements })
            ) {
                Text("Live mirror").tag(true)
                Text("Measurements").tag(false)
            }.pickerStyle(.segmented).labelsHidden()
            if live {
                HStack {
                    Circle().fill(session.running ? Color.mint : .orange).frame(width: 8, height: 8)
                    Text(session.running ? "Live inputs" : "Paused").font(.headline)
                    Spacer()
                    Button("Clear") { session.clearTwin() }
                    if session.error != nil, !session.running {
                        Button("Retry") {
                            mode = .highlights
                        }.buttonStyle(.glass)
                    }
                }
                if let error = session.error {
                    Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 6) {
                    Text(session.twin.held.isEmpty ? "LAST INPUT" : "HELD").font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(
                        mode == .rotate
                            ? "Drag to rotate" : (frame.label.isEmpty ? "Click or scroll" : frame.label)
                    )
                    .font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    HStack {
                        Text("X  \(session.twin.x)")
                        TravelTrace(points: session.twin.trail)
                            .frame(maxWidth: .infinity).frame(height: 42)
                        Text("Y  \(session.twin.y)")
                    }.font(.callout).foregroundStyle(.secondary)
                }.padding(14).background(.white.opacity(0.06), in: .rect(cornerRadius: 14))
                HStack {
                    Text("Physical switches").font(.headline)
                    Spacer()
                    Text("\(session.twin.counts.filter { $0 > 0 }.count) of 11 tested").foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                    ForEach([0, 1, 2, 8, 3, 5, 4, 9, 6, 7, 10], id: \.self) { i in
                        counter(Table.names[i], session.twin.counts[i], frame.down.contains(i))
                    }
                }
                Divider()
                HStack {
                    counter("↑  Wheel up", session.twin.up, frame.direction > 0)
                    counter("↓  Wheel down", session.twin.down, frame.direction < 0)
                }
                Text(
                    "Keep the pointer over the model. Buttons still perform their usual actions. The trail shows recent motion. X and Y show net sensor counts. Wheel totals are USB scroll units."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Lab(pressed: $timed)
            }
        }
        .monospacedDigit()
        .onChange(of: shouldListen, initial: true) { _, enabled in
            if enabled {
                start()
            } else {
                session.stop()
                frame = TwinFrame()
            }
        }
        .onChange(of: session.error) { _, error in
            if error != nil && mode == .highlights { mode = .rotate }
        }
        .onReceive(session.$frame) { if live && frame != $0 { frame = $0 } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session.stop()
        }
        .onDisappear {
            session.stop()
            frame = TwinFrame()
        }
    }

    private func start() {
        guard !session.running else { return }
        session.start(calibration: false, mirror: true)
    }
    private func counter(_ name: String, _ value: Int, _ active: Bool) -> some View {
        HStack {
            Text(name).lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Text(String(value)).fontWeight(.semibold)
        }.padding(.horizontal, 10).frame(height: 32)
            .foregroundStyle(active ? Color.black : value == 0 ? .secondary : Color.mint)
            .background(active ? Color.orange : .white.opacity(0.055), in: .rect(cornerRadius: 9))
    }
}

private struct TravelTrace: View {
    let points: [CGPoint]
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var axes = Path()
            axes.move(to: CGPoint(x: 0, y: center.y))
            axes.addLine(to: CGPoint(x: size.width, y: center.y))
            axes.move(to: CGPoint(x: center.x, y: 0))
            axes.addLine(to: CGPoint(x: center.x, y: size.height))
            context.stroke(axes, with: .color(.white.opacity(0.14)), lineWidth: 1)
            guard let start = points.first else { return }
            var bounds = CGRect(origin: start, size: .zero)
            for point in points { bounds = bounds.union(CGRect(origin: point, size: .zero)) }
            let scale = min(
                (size.width - 10) / max(120, bounds.width), (size.height - 10) / max(120, bounds.height))
            var path = Path()
            for (i, point) in points.enumerated() {
                let position = CGPoint(
                    x: center.x + (point.x - bounds.midX) * scale, y: center.y + (point.y - bounds.midY) * scale)
                if i == 0 { path.move(to: position) } else { path.addLine(to: position) }
            }
            context.stroke(path, with: .color(.mint.opacity(0.7)), lineWidth: 1.5)
            if let tip = path.currentPoint {
                context.fill(
                    Path(ellipseIn: CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6)), with: .color(.mint))
            }
        }.accessibilityLabel("Recent mouse path").help(
            "Last 90 motion samples, scaled to fit. The dot marks the latest position.")
    }
}
