import Foundation

@main struct Check {
    static func main() throws {
        precondition(Inventory.row(productID: 0xc099, transport: "USB").contains("G502 X"))
        precondition(!Inventory.row(productID: 0xc099, transport: "Bluetooth").contains("G502 X"))
        precondition(!Inventory.row(productID: 0xffff, transport: "private label").contains("private label"))
        for dpi in stride(from: 100, through: 25600, by: 50) {
            let b = try Mouse.payload(dpi)
            precondition(b == [0, UInt8(dpi / 256), UInt8(dpi % 256)])
        }
        for invalid in [-1, 0, 50, 101, 25650] {
            precondition((try? Mouse.payload(invalid)) == nil)
        }
        for flags in UInt8.min...UInt8.max {
            for bit: UInt8 in [2, 4] {
                let on = try Mouse.wheelSetting(current: flags, bit: bit, enabled: true)
                let off = try Mouse.wheelSetting(current: flags, bit: bit, enabled: false)
                precondition(on & bit == bit && off & bit == 0 && on ^ off == bit && off == flags & ~bit)
            }
        }
        precondition(Table.decode([0x90, 11, 0, 0]) == "G-Shift")
        precondition(Table.decode([0x80, 2, 1, 0x1b]) == "⌃X")
        var sample = LabSample()
        var packet: [UInt8] = [1, 0, 255, 255, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        for i in 0..<10000 {
            packet.withUnsafeBufferPointer { sample.ingest($0, at: Double(i) / 1000) }
        }
        sample.elapsed = 10
        precondition(sample.peak == 1000 && sample.netX == -10000 && sample.cpi == 2540)
        precondition(sample.clicks[0] == 1 && sample.held == [0])
        packet[0] = 0
        packet[6] = 255
        packet[7] = 1
        packet.withUnsafeBufferPointer { sample.ingest($0, at: 9.9999) }
        precondition(sample.held.isEmpty && sample.wheel == [0, 1, 0, 1])
        var twin = TwinInput()
        for i in 0..<11 {
            twin.buttons(1 << i, at: Double(i))
            twin.buttons(1 << i, at: Double(i) + 0.01)
            precondition(twin.held == [i] && twin.counts[i] == 1)
            twin.buttons(0, at: Double(i) + 0.02)
            precondition(twin.frame(at: Double(i) + 0.05).down == [i])
            precondition(twin.frame(at: Double(i) + 0.15).down.isEmpty)
        }
        twin.buttons(0x411, at: 12)
        precondition(twin.frame(at: 13).down == [0, 4, 10])
        packet.withUnsafeBufferPointer { twin.pointer($0, at: 14) }
        precondition(twin.down == 1 && twin.frame(at: 14).direction == -1)
        packet[6] = 4
        packet.withUnsafeBufferPointer { twin.pointer($0, at: 15) }
        precondition(twin.up == 4 && twin.frame(at: 15).scroll == 3)
        precondition(twin.frame(at: 16).direction == 0 && twin.x == -2)
        print(
            "Passed DPI, wheel flags, factory bindings, 10,000 motion reports, 11 switches, chords and scroll reversal"
        )
        if CommandLine.arguments.contains("--read") {
            let m = try Mouse()
            print(try m.perform(.read))
            print(try m.inspect())
        }
    }
}
