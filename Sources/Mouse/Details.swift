import Foundation

struct DeviceInfo: Equatable {
    let entities: [String]
    let protocolVersion: String
    let features: [String]
    let rates: [Int]
    let slots: Int
    let buttons: Int
    let multiplier: Int
    let flags: UInt8
    let tables: [UInt8: Table]
}

struct Table: Equatable {
    let stages: [Int]
    let standard: Int
    let precision: Int
    let snapping: Bool
    let normal: [String]
    let shifted: [String]

    static let names = [
        "Left click", "Right click", "Wheel click", "Back · G4", "Paddle · G6", "Forward · G5", "Tilt left",
        "Tilt right", "Profile · G9", "DPI up · G8", "DPI down · G7", "Scroll down", "Scroll up",
    ]

    static func decode(_ b: [UInt8]) -> String {
        let code = b.map { String(format: "%02X", $0) }.joined()
        if b[0] == 0x90 {
            let functions = [
                "Disabled", "Scroll left", "Scroll right", "DPI up", "DPI down", "Cycle DPI", "Default DPI",
                "DPI shift", "Next profile", "Previous profile", "Cycle profile", "G-Shift",
            ]
            if b[1] < functions.count { return functions[Int(b[1])] }
            if b[1] == 16 { return "Scroll down" }
            if b[1] == 17 { return "Scroll up" }
        }
        let keys = [
            "80010001": "Primary click", "80010002": "Secondary click", "80010004": "Middle click",
            "80010008": "Back", "80010010": "Forward", "80020117": "⌃T", "8002032B": "⌃⇧Tab", "8002012B": "⌃Tab",
            "80020127": "⌃0", "8002011D": "⌃Z", "8002011B": "⌃X", "800300EA": "Volume down",
            "800300E9": "Volume up", "FFFFFFFF": "Unassigned",
        ]
        return keys[code] ?? "HID " + code
    }

    init(_ bytes: [UInt8]) throws {
        guard bytes.count == 160, bytes[1] < 5, bytes[2] < 5 else { throw Failure("Unexpected profile header.") }
        stages = stride(from: 3, to: 13, by: 2).map { Int(bytes[$0]) + 256 * Int(bytes[$0 + 1]) }
        standard = stages[Int(bytes[1])]
        precision = stages[Int(bytes[2])]
        snapping = bytes[17] == 1
        func bindings(_ base: Int) -> [String] {
            stride(from: base, to: base + 52, by: 4).map { Self.decode(Array(bytes[$0..<$0 + 4])) }
        }
        normal = bindings(32)
        shifted = bindings(96)
    }
}

extension Mouse {
    func inspect() throws -> DeviceInfo {
        let fs = try index(1)
        let fw = try index(3)
        let profiles = try index(0x8100)
        let count = try ask(fs, 0)[0]
        let version = try ask(0, 1, [0, 0, 57])
        let features = try (0..<count).map { i in
            let b = try ask(fs, 1, [i + 1])
            guard b.count >= 4 else { throw Failure("Incomplete feature description.") }
            return String(format: "%02X%02X v%d", b[0], b[1], b[3])
        }
        let entities = try (0..<ask(fw, 0)[0]).map { i -> String in
            let b = try ask(fw, 1, [i])
            guard b.count >= 8 else { throw Failure("Incomplete firmware version.") }
            let name = String(decoding: b[1...3], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            return name + String(format: " %02X.%02X · %02X%02X", b[4], b[5], b[6], b[7])
        }
        let mask = try ask(index(0x8060), 0)[0]
        let wheel = try ask(index(0x2121), 0)
        let layout = try ask(profiles, 0)
        guard layout.starts(with: [1, 4, 1, 5, 2, 11, 16, 0, 255]) else {
            throw Failure("Unsupported onboard memory layout.")
        }
        var tables = [UInt8: Table]()
        for n: UInt8 in [1, 2] {
            let bytes = try stride(from: 0, to: 160, by: 16).flatMap {
                try ask(profiles, 5, [1, n, 0, UInt8($0)])
            }
            tables[n] = try Table(bytes)
        }
        return DeviceInfo(
            entities: entities, protocolVersion: "\(version[0]).\(version[1])", features: features,
            rates: (1...8).filter { mask & (1 << ($0 - 1)) != 0 }.map { 1000 / $0 },
            slots: Int(layout[3]), buttons: Int(layout[5]), multiplier: Int(wheel[0]), flags: wheel[1],
            tables: tables)
    }
    static func wheelSetting(current: UInt8, bit: UInt8, enabled: Bool) throws -> UInt8 {
        guard bit == 2 || bit == 4 else { throw Failure("Unknown wheel setting.") }
        return enabled ? current | bit : current & ~bit
    }
}
