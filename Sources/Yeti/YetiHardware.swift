import Combine
import Foundation

struct YetiHardware: Equatable {
    let gain: UInt8
    let muted: Bool
    let locked: Bool

    enum Change {
        case gain(UInt8)
        case lock(Bool)
        case mute(Bool)
        func parameters(_ state: YetiHardware) throws -> [UInt8] {
            switch self {
            case .gain(let value):
                guard !state.locked, value <= 100 else {
                    throw Failure("Unlock the gain wheel and select a level from 0 to 100.")
                }
                return [0, 1, value]
            case .lock(let value): return [0, 5, value ? 7 : 6]
            case .mute(let value): return [0, 0, value ? 0 : 1]
            }
        }
        func matches(_ state: YetiHardware) -> Bool {
            switch self {
            case .gain(let value): return state.gain == value
            case .lock(let value): return state.locked == value
            case .mute(let value): return state.muted == value
            }
        }
    }

    static func field(_ bytes: [UInt8], _ id: UInt8, _ type: UInt8, _ max: UInt8) throws -> UInt8 {
        guard bytes.count >= 4, bytes.starts(with: [0, id, type]), bytes[3] <= max else {
            throw Failure("Unexpected Yeti GX response for field \(id). Received \(Array(bytes.prefix(4))).")
        }
        return bytes[3]
    }

    static func firmware(on link: YetiHID) throws -> String {
        let fw = try link.index(3)
        for entity in 0..<(try link.ask(fw, 0)[0]) {
            let data = try link.ask(fw, 1, [entity])
            if data.count >= 8 && data[0] == 0 {
                return String(decoding: data[1...3], as: UTF8.self)
                    + String(format: " %02X.%02X · %02X%02X", data[4], data[5], data[6], data[7])
            }
        }
        throw Failure("The microphone did not report its firmware version.")
    }

    static func perform(_ change: Change? = nil, on link: YetiHID) throws -> Self {
        let feature = try link.index(0x8370)
        func read() throws -> Self {
            let locked = try field(link.ask(feature, 2, [0, 2]), 2, 5, 1) == 1
            let gain = try field(link.ask(feature, 2, [0, 1]), 1, 1, 100)
            let muted = try field(link.ask(feature, 2, [0, 0]), 0, 0, 1) == 0
            return Self(gain: gain, muted: muted, locked: locked)
        }
        let current = try read()
        guard let change, !change.matches(current) else { return current }
        _ = try link.ask(feature, 3, change.parameters(current))
        for _ in 0..<4 {
            Thread.sleep(forTimeInterval: 0.05)
            let state = try read()
            if change.matches(state) { return state }
        }
        throw Failure("The Yeti GX did not confirm \(change). Check the wheel LED and G HUB settings.")
    }
}

@MainActor final class HardwareController: ObservableObject {
    @Published var live: YetiHardware?
    @Published var firmware: String?
    @Published var message: String?
    @Published var busy = false
    @Published var draft: Double = 0
    var editing = false
    let connection = YetiConnection()
    @Published var awaitingReply = false
    private var reading = false
    private var generation = 0
    private var commandError: String?
    private let readState: @Sendable (YetiConnection, YetiHardware.Change?) throws -> YetiHardware

    init(
        readState: @escaping @Sendable (YetiConnection, YetiHardware.Change?) throws -> YetiHardware = {
            try YetiHardware.perform($1, on: $0.link())
        }
    ) {
        self.readState = readState
    }

    func stop() {
        generation += 1
        busy = false
        reading = false
        YetiHID.queue.async { [connection] in connection.close() }
    }

    func run(_ change: YetiHardware.Change? = nil, automatic: Bool = false) {
        guard !busy, change != nil || !reading else { return }
        if change != nil { busy = true }
        if !automatic { commandError = nil }
        let ticket = generation
        reading = true
        YetiHID.queue.async { [connection, readState] in
            let result = Result { try readState(connection, change) }
            if case .failure(let error) = result, !(error is YetiTimeout) {
                connection.close()
            }
            DispatchQueue.main.async {
                guard self.generation == ticket else { return }
                if change == nil && self.busy { return }
                self.reading = false
                self.busy = false
                switch result {
                case .success(let value):
                    if self.awaitingReply { self.awaitingReply = false }
                    if self.live != value { self.live = value }
                    if !self.editing && self.draft != Double(value.gain) { self.draft = Double(value.gain) }
                    if self.message != self.commandError { self.message = self.commandError }
                case .failure(let error):
                    // A missed read must not turn off future samples. A command
                    // is never repeated and its failure stays visible.
                    if change != nil {
                        self.commandError =
                            error.localizedDescription + " Change unconfirmed. Check the current setting."
                    }
                    if error is YetiTimeout {
                        self.awaitingReply = true
                        self.message = error.localizedDescription + " Waiting for a fresh reading."
                    } else {
                        self.live = nil
                        self.awaitingReply = false
                        self.message = error.localizedDescription
                    }
                    NSLog("Yeti GX hardware: %@", error.localizedDescription)
                }
            }
            if change == nil && !automatic, case .success = result {
                let version = Result { try YetiHardware.firmware(on: connection.link()) }
                DispatchQueue.main.async {
                    guard self.generation == ticket else { return }
                    switch version {
                    case .success(let text): self.firmware = text
                    case .failure(let error): self.firmware = error.localizedDescription
                    }
                }
            }
        }
    }
}
