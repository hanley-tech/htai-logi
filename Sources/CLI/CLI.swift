import Foundation

@main struct CLI {
    static func main() {
        do {
            let args = CommandLine.arguments.dropFirst()
            if args.elementsEqual(["devices"]) {
                print(try Inventory.report())
                return
            }
            let action: Action
            if args.isEmpty {
                action = .read
            } else if args.count == 1, let dpi = Int(args.first!) {
                _ = try Mouse.payload(dpi)
                action = .dpi(dpi)
            } else {
                throw Failure("Usage: htlogi [DPI | devices]")
            }
            let result = try Mouse().perform(action)
            print("G502 X · \(result.dpi) DPI · \(result.hz) Hz · \(result.source)")
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
