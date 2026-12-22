import Combine
import SwiftUI

@MainActor final class Controller: ObservableObject {
    @Published var microphone =
        CommandLine.arguments.contains("--yeti")
        || (!CommandLine.arguments.contains("--test") && UserDefaults.standard.bool(forKey: "lastMic"))
    {
        didSet { UserDefaults.standard.set(microphone, forKey: "lastMic") }
    }
    @Published var live: Reading?
    @Published var draft = "800"
    @Published var busy = false
    @Published var issue: String?
    @Published var favorites =
        UserDefaults.standard.array(forKey: "favorites") as? [Int] ?? [400, 800, 1200, 1600, 3200]
    {
        didSet { UserDefaults.standard.set(favorites, forKey: "favorites") }
    }
    @Published var info: DeviceInfo?
    var start: Int?
    private let queue = DispatchQueue(label: "htlogi.usb")
    var value: Int? {
        guard let n = Int(draft), (try? Mouse.payload(n)) != nil else { return nil }
        return n
    }
    func run(_ action: Action = .read, passive: Bool = false) {
        guard !busy else { return }
        if !passive { busy = true }
        let inspect = info == nil
        queue.async {
            let result = Result {
                let mouse = try Mouse()
                let details = inspect ? try mouse.inspect() : nil
                return (try mouse.perform(action), details)
            }
            DispatchQueue.main.async {
                if passive && self.busy { return }
                self.busy = false
                switch result {
                case .success(let (reading, details)):
                    if let details { self.info = details }
                    if !passive || self.live == nil
                        || (self.value == self.live?.dpi && reading.dpi != self.live?.dpi)
                    {
                        self.draft = String(reading.dpi)
                    }
                    if self.start == nil { self.start = reading.dpi }
                    self.live = reading
                    self.issue = nil
                case .failure(let error):
                    self.issue = error.localizedDescription
                    self.live = nil
                    self.info = nil
                    NSLog("HT Logi: %@", error.localizedDescription)
                }
            }
        }
    }
}

private let mint = Color(red: 0.34, green: 0.93, blue: 0.79)
struct Panel: View {
    @ObservedObject var model: Controller
    @Environment(\.controlActiveState) var state
    #if PREVIEW
        @State private var tab = Preview.tab
        @State private var white = Preview.tab == 1 || Preview.tab == 2
        @State private var angle = Preview.tab % 3
    #else
        @State private var tab = CommandLine.arguments.contains("--test") ? 2 : 0
        @AppStorage("whiteFinish") private var white = false
        @State private var angle = 0
    #endif
    @AppStorage("detailedModels") private var detailed = false
    @State private var selected: Int?
    @State private var pressed = Set<Int>()
    @State private var twin = TwinFrame()
    #if PREVIEW
        @State private var mirrorMode = MirrorMode.rotate
    #else
        @State private var mirrorMode = MirrorMode.highlights
    #endif
    private var highlighting: Bool { tab == 2 && mirrorMode == .highlights }
    private var highlightSwitch: Binding<Bool> {
        Binding(
            get: { highlighting },
            set: { enabled in
                if enabled { tab = 2 }
                mirrorMode = enabled ? .highlights : .rotate
            })
    }
    private var modelHint: String {
        if highlighting { return twin.label.isEmpty ? "Click and scroll over the model" : twin.label }
        if tab == 2 { return mirrorMode == .rotate ? "Drag to rotate" : "Follow the measurement instructions" }
        return selected.map { Table.names[$0] } ?? "Drag to rotate  ·  Click a button to inspect"
    }
    @State private var preview: UInt8 = 1
    @State private var shifted = false
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    private var slider: Binding<Double> {
        Binding(
            get: { log2(Double(min(25600, max(100, Int(model.draft) ?? 100))) / 100) },
            set: { model.draft = String(Int((pow(2, $0) * 2).rounded()) * 50) })
    }
    private var active: UInt8? {
        guard let live = model.live, live.factory else { return nil }
        return live.profile[1]
    }
    var body: some View {
        if model.microphone {
            YetiPanel(microphone: $model.microphone)
        } else {
            mousePanel
        }
    }
    private var mousePanel: some View {
        VStack(spacing: 14) {
            HStack {
                DeviceSwitch(microphone: $model.microphone)
                ModelPicker(detailed: $detailed)
                Spacer()
                Circle().fill(model.live == nil ? .orange : mint).frame(width: 7, height: 7)
                Text(model.live != nil ? "Connected" : model.busy ? "Connecting" : "Unavailable")
                Button {
                    model.run()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.glass).disabled(model.busy).help("Refresh mouse settings")
            }.padding(.horizontal, 7)
            if let issue = model.issue {
                HStack {
                    Text(issue).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Input Monitoring") {
                        NSWorkspace.shared.open(
                            URL(
                                string:
                                    "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
                        )
                    }
                }.padding(10)
            }
            HStack(alignment: .top, spacing: 14) {
                stage
                VStack(spacing: 12) {
                    GlassSelector(
                        selection: $tab,
                        options: [
                            (0, "Tune", "slider.horizontal.3"), (1, "Buttons", "cursorarrow"),
                            (2, "Test", "waveform.path.ecg"), (3, "Device", "cpu"),
                        ])
                    ScrollView {
                        VStack(spacing: 12) {
                            switch tab {
                            case 1: bindings
                            case 2: TestPage(frame: $twin, timed: $pressed, mode: $mirrorMode).module()
                            case 3: device
                            default: tuning
                            }
                        }.padding(2)
                    }.scrollIndicators(.automatic)
                }.frame(minWidth: 415, maxWidth: 510)
            }
        }
        .padding(18).frame(minWidth: 850, minHeight: 590)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.075, green: 0.16, blue: 0.19), Color(red: 0.065, green: 0.073, blue: 0.106),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .tint(mint).preferredColorScheme(.dark)
        .onAppear { model.run() }
        .onChange(of: active) { _, n in
            if let n {
                preview = n
                shifted = false
            }
        }
        .onChange(of: tab) { _, n in
            if n != 1 { selected = nil }
            if n != 2 {
                mirrorMode = .highlights
                pressed = []
                twin = TwinFrame()
            }
        }
        .onReceive(timer) { _ in
            if state == .key && model.live != nil { model.run(passive: true) }
        }
    }

    var stage: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                HStack {
                    GlassSelector(
                        selection: $angle, options: [(0, "3D", "cube"), (1, "Top", nil), (2, "Side", nil)]
                    )
                    .frame(maxWidth: 246)
                    Spacer(minLength: 6)
                    ForEach([false, true], id: \.self) { finish in
                        Button {
                            white = finish
                        } label: {
                            Circle().fill(finish ? Color.white : Color.black)
                                .frame(width: 20, height: 20)
                                .overlay(Circle().stroke(.white.opacity(0.4)))
                                .padding(3)
                                .overlay(Circle().stroke(white == finish ? mint : .clear, lineWidth: 2))
                                .frame(width: 30, height: 32).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(finish ? "White mouse" : "Black mouse")
                            .accessibilityAddTraits(white == finish ? .isSelected : [])
                            .help(finish ? "White model" : "Black model")
                    }
                }.padding(.horizontal, 16).padding(.top, 14)
                MouseModel(
                    white: white, detailed: detailed, twin: twin, testing: tab == 2 && mirrorMode != .rotate,
                    units: ((model.live?.wheel ?? 0) & 2) == 2 ? 8 : 1, pressed: pressed.union(twin.down),
                    selected: selected, angle: angle
                ) { id in
                    if tab != 2 {
                        selected = id
                        tab = 1
                    }
                }.id([white, detailed]).frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(modelHint)
                    .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(selected == nil ? Color.secondary : mint)
                    .padding(.bottom, 10)
                if tab != 2 || mirrorMode != .measurements {
                    Toggle("Live highlights", isOn: highlightSwitch)
                        .toggleStyle(.switch)
                        .fixedSize()
                        .help("Turn on to mirror physical buttons and scrolling. Turn off to drag the model.")
                        .padding(.bottom, 14)
                }
            }
            .background(
                RadialGradient(
                    colors: [
                        Color(red: 0.28, green: 0.39, blue: 0.46), Color(red: 0.085, green: 0.13, blue: 0.17),
                    ], center: .center, startRadius: 0, endRadius: 285)
            )
            .clipShape(.rect(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.1)))
            HStack {
                metric("DPI", model.live.map { String($0.dpi) })
                Divider().frame(height: 36)
                metric("Report Hz", model.live.map { String($0.hz) })
                Divider().frame(height: 36)
                metric("Wheel", model.live.map { $0.ratchet ? "Ratchet" : "Free" })
            }.module()
            HStack {
                Text("Profile").font(.headline)
                Spacer()
                if let active {
                    GlassSelector(
                        selection: Binding(get: { active }, set: { model.run(.profile($0)) }),
                        options: [(1, "Gaming", nil), (2, "Productivity", nil)]
                    ).frame(maxWidth: 260)
                        .disabled(model.busy).help("Switch profile and reload DPI and button assignments")
                } else {
                    Text(model.live?.source ?? "—")
                }
            }.module()
        }
    }

    func metric(_ label: String, _ value: String?) -> some View {
        VStack(spacing: 3) {
            Text(value ?? "—").font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(mint)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder var tuning: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sensitivity").font(.headline)
                Spacer()
                if let start = model.start {
                    Button("Restore \(String(start)) DPI") { model.run(.dpi(start)) }.buttonStyle(.plain)
                        .foregroundStyle(mint)
                }
            }
            HStack {
                TextField("DPI", text: $model.draft).textFieldStyle(.plain)
                    .font(.system(size: 36, weight: .semibold, design: .rounded)).monospacedDigit()
                    .frame(width: 122).onSubmit { apply() }
                Text("DPI").foregroundStyle(.secondary)
                Spacer()
                ForEach([-50, 50], id: \.self) { step in
                    Button(step < 0 ? "−50" : "+50") { model.draft = String((model.value ?? 0) + step) }
                        .disabled(model.value == nil || !Mouse.range.contains((model.value ?? 0) + step))
                }
                Button("Apply") { apply() }.buttonStyle(.glassProminent)
                    .disabled(model.value == nil || model.value == model.live?.dpi)
            }
            Slider(value: slider, in: 0...8).accessibilityLabel("DPI")
            HStack {
                Text("100")
                Spacer()
                Text("Steps of 50")
                Spacer()
                Text("25,600")
            }.font(.caption).foregroundStyle(model.value == nil ? Color.orange : Color.secondary)
            Divider()
            HStack {
                Text("Mac presets").font(.headline)
                Spacer()
                let saved = model.favorites.contains(model.value ?? -1)
                Button(saved ? "Remove preset" : "Save preset", systemImage: saved ? "star.fill" : "star") {
                    if let n = model.value {
                        if saved {
                            model.favorites.removeAll { $0 == n }
                        } else {
                            model.favorites = (model.favorites + [n]).sorted()
                        }
                    }
                }.buttonStyle(.plain).foregroundStyle(mint).disabled(model.value == nil)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64))]) {
                ForEach(model.favorites, id: \.self) { n in chip(n, model.live?.dpi == n) { model.run(.dpi(n)) } }
            }
        }.module().disabled(model.busy || model.live == nil)
        if let active, let t = model.info?.tables[active] {
            VStack(alignment: .leading, spacing: 10) {
                Text("Onboard DPI stages").font(.headline)
                HStack {
                    ForEach(t.stages.indices, id: \.self) { i in
                        chip(t.stages[i], model.live?.stage == UInt8(i) && model.live?.dpi == t.stages[i]) {
                            model.run(.stage(active, UInt8(i), t.stages[i]))
                        }
                    }
                }
                Text(
                    "Default \(String(t.standard)) DPI   ·   "
                        + (active == 1 ? "Paddle holds \(t.precision) DPI" : "Paddle activates G-Shift")
                ).font(.callout).foregroundStyle(.secondary)
            }.module().disabled(model.busy)
        }
        if let live = model.live, let info = model.info {
            VStack(alignment: .leading, spacing: 10) {
                Text("Scroll wheel").font(.headline)
                if info.flags & 8 != 0 { wheelToggle("Invert vertical scrolling", 4, live) }
                if info.multiplier > 1 { wheelToggle("High resolution (\(info.multiplier)×)", 2, live) }
                Text(
                    "Use the switch behind the wheel to change ratchet mode. High resolution can speed up scrolling on macOS."
                ).font(.callout).foregroundStyle(.secondary)
            }.toggleStyle(.switch).module().disabled(model.busy)
        }
        Text("Live changes can reset on a profile switch or reconnect. Presets stay on this Mac.").font(.caption)
            .foregroundStyle(.secondary)
    }
    func apply() { if let n = model.value { model.run(.dpi(n)) } }
    func chip(_ n: Int, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(String(n)).monospacedDigit().fontWeight(.medium).frame(maxWidth: .infinity, minHeight: 30)
                .foregroundStyle(on ? mint : .white).background(
                    on ? mint.opacity(0.17) : .white.opacity(0.07), in: .rect(cornerRadius: 10))
        }.buttonStyle(.plain)
    }
    func wheelToggle(_ title: String, _ bit: UInt8, _ live: Reading) -> some View {
        Toggle(title, isOn: Binding(get: { live.wheel & bit != 0 }, set: { model.run(.wheel(bit, $0)) }))
    }
    @ViewBuilder var bindings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Factory assignments").font(.headline)
            GlassSelector(selection: $preview, options: [(1, "Gaming", nil), (2, "Productivity", nil)])
            if preview == 2 { Toggle("Show G-Shift layer", isOn: $shifted).toggleStyle(.switch) }
            Text("Preview only. Select a row to locate it on the mouse.").foregroundStyle(.secondary)
            if let t = model.info?.tables[preview] {
                let rows = preview == 2 && shifted ? t.shifted : t.normal
                ForEach(0..<(preview == 1 ? 11 : 13), id: \.self) { i in
                    Button {
                        selected = i
                        angle = [3, 4, 5].contains(i) ? 2 : 1
                    } label: {
                        HStack {
                            Text(Table.names[i])
                            Spacer()
                            Text(rows[i]).fontWeight(.medium).foregroundStyle(mint)
                        }.padding(.horizontal, 8).frame(height: 27)
                            .background(
                                selected == i ? mint.opacity(0.14) : Color.clear, in: .rect(cornerRadius: 8)
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if preview == 2 {
                    Text("⌃ is Control, ⇧ is Shift. These shortcuts come from the mouse’s factory profile.").font(
                        .callout
                    ).foregroundStyle(.secondary)
                }
            }
        }.module()
    }
    @ViewBuilder var device: some View {
        if let info = model.info {
            VStack(alignment: .leading, spacing: 12) {
                Text("Device details").font(.headline)
                LabeledContent("USB", value: "046D : C099")
                LabeledContent("Sensor", value: "HERO 25K")
                LabeledContent("HID++", value: info.protocolVersion)
                ForEach(info.entities, id: \.self) { value in
                    LabeledContent(value.hasPrefix("BL") ? "Bootloader" : "Firmware", value: value)
                }
                Divider()
                LabeledContent("Hardware buttons", value: "\(info.buttons)")
                LabeledContent("Memory", value: "\(info.slots) slots · \(info.tables.count) factory profiles")
                LabeledContent("Report rates", value: info.rates.map(String.init).joined(separator: " / ") + " Hz")
                if let active, let t = info.tables[active] {
                    LabeledContent("Profile angle snapping", value: t.snapping ? "On" : "Off")
                }
                Text("Report rates are advertised by the mouse. Onboard mode rejected direct polling changes.")
                    .foregroundStyle(.secondary)
            }.module()
            VStack(alignment: .leading, spacing: 12) {
                Text("HID++ features · \(info.features.count)").font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(info.features, id: \.self) { Text($0).font(.system(.caption, design: .monospaced)) }
                }
            }.module().textSelection(.enabled)
        } else {
            Text("Connect a wired G502 X and refresh.")
        }
    }
}
