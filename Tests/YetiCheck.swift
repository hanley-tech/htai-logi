import AppKit
import Foundation

@main struct YetiCheck {
    private final class Script: @unchecked Sendable {
        var step = 0
        func read(_ change: YetiHardware.Change?) throws -> YetiHardware {
            dispatchPrecondition(condition: .onQueue(YetiHID.queue))
            step += 1
            precondition((change != nil) == (step == 4))
            if [2, 4].contains(step) { throw YetiTimeout(label: "Simulated missing reply") }
            return YetiHardware(gain: UInt8(step), muted: false, locked: false)
        }
    }

    @MainActor static func checkRecovery() {
        let script = Script()
        let controller = HardwareController { _, change in try script.read(change) }
        func tick(_ command: YetiHardware.Change? = nil) {
            controller.run(command, automatic: command == nil)
            YetiHID.queue.sync {}
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        tick()
        precondition(controller.live?.gain == 1)
        tick()
        precondition(controller.awaitingReply && controller.live?.gain == 1 && controller.message != nil)
        tick()
        precondition(!controller.awaitingReply && controller.live?.gain == 3 && controller.message == nil)
        tick(.gain(4))
        precondition(controller.awaitingReply)
        tick()
        precondition(
            !controller.awaitingReply && controller.live?.gain == 5
                && controller.message?.contains("unconfirmed") == true)
        controller.stop()
        print("Missing read and write replies handled without repeating the command")
    }

    @MainActor static func main() throws {
        checkRecovery()
        var draft = YetiDraft()
        let base = NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)
        draft.brightness = 50
        precondition(!draft.animates && draft.shade(phase: 0.5, base: base).redComponent == 0.5)
        draft.effect = .breathe
        precondition(draft.animates && draft.shade(phase: 0.5, base: base).redComponent == 0)
        precondition(draft.shade(phase: 1, base: base).greenComponent == 0.25)
        for effect: YetiEffect in [.cycle, .wave] {
            draft.effect = effect
            precondition(draft.shade(phase: 0, base: nil) == draft.shade(phase: 1, base: nil))
            precondition(draft.shade(phase: 0, base: nil) != draft.shade(phase: 0.5, base: nil))
        }
        draft.reduceMotion = true
        precondition(!draft.animates)
        draft.reduceMotion = false
        draft.brightness = 0
        precondition(!draft.animates)
        print("RGB preview brightness, breathing, hue loops and reduced motion passed")
        let sample = YetiStatus(
            id: 20, gain: 0.5, db: -6, limits: -12...0, muted: false, rate: 48000,
            rates: [48000, 96000], isDefault: true, inUse: false, gainWritable: true, muteWritable: true,
            rateWritable: true)
        for change: YetiChange in [.gain(-12), .gain(0), .mute(true), .rate(96000)] { try change.validate(sample) }
        for change: YetiChange in [.gain(-14), .gain(1), .gain(.nan), .rate(44100)] {
            precondition((try? change.validate(sample)) == nil)
        }
        precondition(YetiChange.gain(-6).confirmed(sample) && !YetiChange.mute(true).confirmed(sample))
        var signal = VoiceSample()
        signal.accept([-16384, 0, 16384], recording: false)
        precondition(abs(VoiceSample.db(signal.peak) + 6.0206) < 0.01 && signal.pcm.isEmpty)
        signal.accept([Int16.min, 0], recording: true)
        precondition(signal.clipped && signal.wave().count == 48)
        signal.accept(Array(repeating: 1, count: VoiceSample.limit), recording: true)
        precondition(signal.full && signal.seconds == 10)
        print("Yeti gain, mute, rate, metering, clipping and recording cap checks passed")
        let hw = YetiHardware(gain: 63, muted: false, locked: false)
        let locked = YetiHardware(gain: 63, muted: false, locked: true)
        let setLock = try YetiHardware.Change.lock(true).parameters(hw)
        let setMute = try YetiHardware.Change.mute(true).parameters(hw)
        let setGain = try YetiHardware.Change.gain(42).parameters(hw)
        precondition(setLock == [0, 5, 7] && setMute == [0, 0, 0] && setGain == [0, 1, 42])
        precondition((try? YetiHardware.Change.gain(30).parameters(locked)) == nil)
        precondition((try? YetiHardware.field([0, 1, 1, 101], 1, 1, 100)) == nil)
        let expected: [(YetiEffect, UInt8, [UInt8])] = [
            (.solid, 0, [0, 0, 50, 100, 127, 0, 0, 0, 0, 0, 0, 0, 1]),
            (.breathe, 1, [0, 1, 100, 200, 255, 11, 184, 0, 50, 0, 0, 0, 1]),
            (.cycle, 2, [0, 2, 0, 255, 0, 0, 0, 0, 11, 184, 50, 0, 1]),
            (.wave, 1, [1, 1, 0, 255, 0, 0, 0, 0, 11, 184, 50, 0, 1]),
        ]
        for (effect, index, packet) in expected {
            precondition(
                effect.command(index: index, rgb: [100, 200, 255], period: 3000, brightness: 50) == packet)
        }
        print("Hardware field, lock, mute, gain and four RGB packet checks passed")
        if CommandLine.arguments.contains("--read") {
            print(try YetiAudio.find().read())
            let mic = try YetiHID()
            print(try YetiHardware.perform(on: mic), try YetiHardware.firmware(on: mic))
            if let i = CommandLine.arguments.firstIndex(of: "--poll"), i + 1 < CommandLine.arguments.count,
                let count = Int(CommandLine.arguments[i + 1]), count > 0
            {
                var maxDuration = 0.0
                for _ in 0..<count {
                    let start = ProcessInfo.processInfo.systemUptime
                    _ = try YetiHardware.perform(on: mic)
                    maxDuration = max(maxDuration, ProcessInfo.processInfo.systemUptime - start)
                    Thread.sleep(forTimeInterval: 0.06)
                }
                print("Verified \(count) microphone samples. Longest sample \(Int(maxDuration*1000)) ms")
            }
            let feature = try mic.index(0x8071)
            for effect in YetiEffect.allCases { print(effect.rawValue, try effect.resolve(mic, feature: feature)) }
        }
    }
}
