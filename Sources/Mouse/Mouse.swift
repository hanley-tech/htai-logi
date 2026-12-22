import Foundation
import IOKit.hid

final class Mouse {
    private let device: IOHIDDevice
    private let responseMode = "HTLogiResponse" as CFString
    private var physical: ((UInt16) -> Void)?
    private var buttonFeature: UInt8?
    private var reply = [UInt8]()
    private var feature: UInt8 = 0
    private var command: UInt8 = 0
    private let buffer: UnsafeMutablePointer<UInt8>
    private let loop = CFRunLoopGetCurrent()!

    init() throws {
        let manager = IOHIDManagerCreate(nil, 0)
        IOHIDManagerSetDeviceMatching(manager, ["VendorID": 0x046d, "ProductID": 0xc099] as CFDictionary)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        let matches = devices.filter {
            IOHIDDeviceGetProperty($0, "MaxOutputReportSize" as CFString) as? Int == 20
        }
        guard matches.count == 1, let d = matches.first else {
            throw Failure(
                "Found \(matches.count) compatible interfaces. Connect one wired G502 X over USB and refresh.")
        }
        device = d
        let result = IOHIDDeviceOpen(d, 0)
        guard result == 0 else {
            throw Failure(
                String(
                    format:
                        "Cannot open mouse (0x%08x). Check Input Monitoring in System Settings → Privacy & Security, then relaunch.",
                    result))
        }
        buffer = .allocate(capacity: 64)
        IOHIDDeviceScheduleWithRunLoop(d, loop, responseMode)
        IOHIDDeviceRegisterInputReportCallback(
            d, buffer, 64,
            { context, status, _, _, _, data, length in
                guard status == 0, length >= 7, data[1] == 255, let context else { return }
                let m = Unmanaged<Mouse>.fromOpaque(context).takeUnretainedValue()
                if data[2] == m.buttonFeature, data[3] == 0 {
                    m.physical?(UInt16(data[4]) << 8 | UInt16(data[5]))
                    return
                }
                if (data[2] == m.feature && data[3] == m.command)
                    || (data[2] == 255 && data[3] == m.feature && data[4] == m.command)
                {
                    m.reply = Array(UnsafeBufferPointer(start: data, count: length))
                }
            }, Unmanaged.passUnretained(self).toOpaque())
    }
    // HID++ 0x8110 reports physical switches even when firmware consumes
    // the action. No remap or exclusive grab. Keep command waits isolated
    // from SwiftUI and tracking events on the main run loop.
    func beginButtons(_ receive: @escaping (UInt16) -> Void) throws {
        let i = try index(0x8110)
        guard try ask(i, 0)[0] == 11 else { throw Failure("Unexpected physical switch count.") }
        buttonFeature = i
        physical = receive
        try ask(i, 1)
        IOHIDDeviceUnscheduleFromRunLoop(device, loop, responseMode)
        IOHIDDeviceScheduleWithRunLoop(device, loop, CFRunLoopMode.commonModes.rawValue)
    }

    func endButtons() throws {
        guard let i = buttonFeature else { return }
        physical = nil
        buttonFeature = nil
        IOHIDDeviceUnscheduleFromRunLoop(device, loop, CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceScheduleWithRunLoop(device, loop, responseMode)
        try ask(i, 2)
    }

    deinit {
        IOHIDDeviceUnscheduleFromRunLoop(device, loop, responseMode)
        IOHIDDeviceClose(device, 0)
        buffer.deallocate()
    }

    @discardableResult
    func ask(_ index: UInt8, _ fn: UInt8, _ params: [UInt8] = []) throws -> [UInt8] {
        feature = index
        command = fn << 4 | 0xb
        reply = []
        let request = [0x11, 255, index, command] + params + [UInt8](repeating: 0, count: 16 - params.count)
        let status = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 17, request, 20)
        let label = String(format: "HID++ %02X/%X", index, fn)
        guard status == 0 else { throw Failure(String(format: "%@ could not send (0x%08x).", label, status)) }
        let end = Date().addingTimeInterval(0.8)
        while reply.isEmpty && Date() < end { CFRunLoopRunInMode(CFRunLoopMode(responseMode), 0.01, true) }
        guard !reply.isEmpty else {
            throw Failure(
                "\(label) timed out. Check Input Monitoring access and quit G HUB if it is controlling the mouse.")
        }
        if reply[2] == 255 { throw Failure("\(label) rejected by mouse (\(reply[5])).") }
        return Array(reply.dropFirst(4))
    }
    func index(_ id: UInt16) throws -> UInt8 {
        let value = try ask(0, 0, [UInt8(id >> 8), UInt8(truncatingIfNeeded: id)])[0]
        guard value != 0 else { throw Failure(String(format: "Missing HID++ feature %04X", id)) }
        return value
    }
}

struct Reading: Equatable {
    let dpi: Int
    let hz: Int
    let mode: UInt8
    let profile: [UInt8]
    let factory: Bool
    let wheel: UInt8
    let ratchet: Bool
    let stage: UInt8?
    var source: String {
        if mode == 2 { return "Host software" }
        if factory { return profile[1] == 1 ? "Gaming" : "Productivity" }
        return "Onboard \(profile[0]).\(profile[1])"
    }
}

enum Action {
    case read
    case dpi(Int)
    case profile(UInt8)
    case wheel(UInt8, Bool)
    case stage(UInt8, UInt8, Int)
}

extension Mouse {
    static let range = 100...25600
    static func payload(_ dpi: Int) throws -> [UInt8] {
        guard range.contains(dpi), dpi % 50 == 0 else {
            throw Failure("Choose 100–25,600 DPI in steps of 50.")
        }
        return [0, UInt8(dpi >> 8), UInt8(dpi & 255)]
    }

    func perform(_ action: Action) throws -> Reading {
        let sensor = try index(0x2201)
        let rate = try index(0x8060)
        let profiles = try index(0x8100)
        guard try ask(sensor, 1).starts(with: [0, 0, 100, 224, 50, 100, 0]) else {
            throw Failure("Unrecognized DPI range. Check the device model.")
        }
        let mode = try ask(profiles, 2)[0]
        func current() throws -> [UInt8] {
            mode == 1 ? Array(try ask(profiles, 4).prefix(2)) : []
        }
        let initial = try current()
        var factory = false
        if initial == [1, 1] || initial == [1, 2] {
            let directory = try ask(profiles, 5, [0, 0, 0, 0])
            factory =
                try directory.count == 16 && directory.allSatisfy { $0 == 255 }
                && ask(profiles, 5, [1, 0, 0, 0]).starts(with: [1, 1, 1, 255, 1, 2, 1, 255])
        }
        let scroll = try index(0x2121)
        var expectedWheel: UInt8?
        switch action {
        case .wheel(let bit, let enabled):
            let caps = try ask(scroll, 0)
            guard bit == 2 ? caps[0] > 1 : caps[1] & 8 != 0 else { throw Failure("Unsupported wheel setting.") }
            let value = try Self.wheelSetting(current: ask(scroll, 1)[0], bit: bit, enabled: enabled)
            try ask(scroll, 2, [value])
            expectedWheel = value
        case .stage(let n, let slot, _):
            guard factory, initial == [1, n], slot < 5 else {
                throw Failure("Profile changed. Refresh before selecting a DPI stage.")
            }
            try ask(profiles, 12, [slot])
        case .read: break
        case .dpi(let dpi): try ask(sensor, 3, Self.payload(dpi))
        case .profile(let n):
            guard factory, n == 1 || n == 2 else {
                throw Failure("Factory profiles unavailable. Refresh the mouse.")
            }
            try ask(profiles, 3, [1, n])
            Thread.sleep(forTimeInterval: 0.08)
        }
        let data = try ask(sensor, 2)
        let ms = try ask(rate, 1)[0]
        let dpi = Int(data[1]) * 256 + Int(data[2])
        guard ms > 0, Self.range.contains(dpi) else { throw Failure("Invalid sensor reading. Refresh the mouse.") }
        let profile = try current()
        if case .dpi(let expected) = action, dpi != expected {
            throw Failure("Requested \(expected) DPI but the mouse reports \(dpi). Check G HUB and refresh.")
        }
        if case .profile(let n) = action, profile != [1, n] {
            throw Failure("The profile switch could not be verified. Refresh the mouse.")
        }
        let wheel = try ask(scroll, 1)[0]
        if let expectedWheel, expectedWheel != wheel { throw Failure("Mouse did not confirm the wheel change.") }
        let stage = factory ? try ask(profiles, 11)[0] : nil
        if case .stage(_, let slot, let expected) = action, slot != stage || dpi != expected {
            throw Failure("Mouse did not confirm the requested DPI stage.")
        }
        return Reading(
            dpi: dpi, hz: 1000 / Int(ms), mode: mode, profile: profile,
            factory: factory && profile.first == 1 && [1, 2].contains(profile[1]), wheel: wheel,
            ratchet: try ask(scroll, 3)[0] & 1 != 0, stage: stage)
    }
}
