import CoreAudio
import Foundation

struct YetiStatus: Equatable {
    let id: AudioDeviceID
    let gain: Float
    let db: Float
    let limits: ClosedRange<Float>
    let muted: Bool
    let rate: Double
    let rates: [Double]
    let isDefault: Bool
    let inUse: Bool
    let gainWritable: Bool
    let muteWritable: Bool
    let rateWritable: Bool
}

enum YetiChange {
    case mute(Bool)
    case gain(Float)
    case rate(Double)
    func validate(_ input: YetiStatus) throws {
        switch self {
        case .mute where !input.muteWritable: throw Failure("Mute is read-only on this device.")
        case .gain(let db) where !input.gainWritable || !input.limits.contains(db):
            throw Failure("The requested gain is outside the available input range.")
        case .rate(let hz) where !input.rateWritable || !input.rates.contains(hz) || input.inUse:
            throw Failure("Select a supported sample rate while the microphone is idle.")
        default: break
        }
    }
    func confirmed(_ input: YetiStatus) -> Bool {
        switch self {
        case .mute(let value): return value == input.muted
        case .gain(let value): return abs(value - input.db) < 0.51
        case .rate(let value): return abs(value - input.rate) < 1
        }
    }
}

struct YetiAudio {
    let id: AudioDeviceID
    private static let system = YetiAudio(id: AudioObjectID(kAudioObjectSystemObject))
    private static let input = kAudioDevicePropertyScopeInput
    private static let model = "Yeti GX:046D:0AFC"
    private func address(_ selector: UInt32, _ scope: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private func check(_ status: OSStatus, _ selector: UInt32) throws {
        if status != noErr {
            let key = String(decoding: withUnsafeBytes(of: selector.bigEndian, Array.init), as: UTF8.self)
            throw Failure("Core Audio \(key) on device \(id) failed (\(status)).")
        }
    }
    private func get<T>(_ key: UInt32, _ initial: T, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal) throws -> T
    {
        var addr = address(key, scope)
        var result = initial
        var size = UInt32(MemoryLayout<T>.size)
        let code = withUnsafeMutableBytes(of: &result) {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0.baseAddress!)
        }
        try check(code, key)
        guard size == MemoryLayout<T>.size else { throw Failure("Incomplete Core Audio property \(key).") }
        return result
    }
    private func list<T>(_ key: UInt32, _ empty: T) throws -> [T] {
        var addr = address(key, kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size), key)
        if size == 0 { return [] }
        let stride = MemoryLayout<T>.stride
        guard Int(size) % stride == 0 else { throw Failure("Invalid Core Audio list \(key).") }
        var result = Array(repeating: empty, count: Int(size) / stride)
        let code = result.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0.baseAddress!)
        }
        try check(code, key)
        return Array(result.prefix(Int(size) / stride))
    }
    private func writable(_ key: UInt32, _ scope: UInt32) throws -> Bool {
        var addr = address(key, scope)
        var flag: DarwinBoolean = false
        try check(AudioObjectIsPropertySettable(id, &addr, &flag), key)
        return flag.boolValue
    }
    private func matches() throws -> Bool {
        var addr = address(kAudioDevicePropertyModelUID, kAudioObjectPropertyScopeGlobal)
        guard AudioObjectHasProperty(id, &addr) else { return false }
        let uid = try get(kAudioDevicePropertyModelUID, Optional<Unmanaged<CFString>>.none)
        return uid?.takeRetainedValue() as String? == Self.model
    }
    static func find() throws -> YetiAudio {
        let ids = try system.list(kAudioHardwarePropertyDevices, UInt32(0))
        let matches = try ids.map { YetiAudio(id: $0) }.filter { try $0.matches() }
        guard matches.count == 1 else {
            throw Failure("Found \(matches.count) Yeti GX inputs. Connect one USB Yeti GX and refresh.")
        }
        return matches[0]
    }
    func read() throws -> YetiStatus {
        guard try matches() else { throw Failure("Yeti GX disconnected. Refresh to find it again.") }
        let input = Self.input
        let limits = try get(kAudioDevicePropertyVolumeRangeDecibels, AudioValueRange(), input)
        let db = try get(kAudioDevicePropertyVolumeDecibels, Float(0), input)
        let gain = try get(kAudioDevicePropertyVolumeScalar, Float(0), input)
        let rates = try list(kAudioDevicePropertyAvailableNominalSampleRates, AudioValueRange())
        guard limits.mMinimum < limits.mMaximum, db.isFinite, (0...1).contains(gain) else {
            throw Failure("Invalid Yeti GX input gain data.")
        }
        return try YetiStatus(
            id: id, gain: gain, db: db, limits: Float(limits.mMinimum)...Float(limits.mMaximum),
            muted: get(kAudioDevicePropertyMute, UInt32(0), input) != 0,
            rate: get(kAudioDevicePropertyNominalSampleRate, Double(0)),
            rates: rates.filter { $0.mMinimum == $0.mMaximum }.map(\.mMinimum),
            isDefault: Self.system.get(kAudioHardwarePropertyDefaultInputDevice, UInt32(0)) == id,
            inUse: get(kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0,
            gainWritable: writable(kAudioDevicePropertyVolumeDecibels, input),
            muteWritable: writable(kAudioDevicePropertyMute, input),
            rateWritable: writable(kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal))
    }
    private func set<T>(_ key: UInt32, _ value: T, _ scope: UInt32) throws {
        var addr = address(key, scope)
        let status = withUnsafeBytes(of: value) {
            AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32($0.count), $0.baseAddress!)
        }
        try check(status, key)
    }
    func apply(_ change: YetiChange) throws -> YetiStatus {
        let before = try read()
        try change.validate(before)
        if change.confirmed(before) { return before }
        switch change {
        case .mute(let flag): try set(kAudioDevicePropertyMute, UInt32(flag ? 1 : 0), Self.input)
        case .gain(let db): try set(kAudioDevicePropertyVolumeDecibels, db, Self.input)
        case .rate(let rate): try set(kAudioDevicePropertyNominalSampleRate, rate, kAudioObjectPropertyScopeGlobal)
        }
        for _ in 0..<15 {
            Thread.sleep(forTimeInterval: 0.04)
            let result = try read()
            if change.confirmed(result) { return result }
        }
        throw Failure("Yeti GX did not confirm \(change). Check Smart Audio Lock and other audio apps.")
    }
}
