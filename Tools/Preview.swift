import SwiftUI

@main struct Preview {
    static let tab = Int(CommandLine.arguments[1])!
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 946, height: 720), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        win.title = "HT Logi"

        if CommandLine.arguments.contains("--yeti") {
            win.contentView = NSHostingView(rootView: YetiPanel(microphone: .constant(true)))
        } else {
            win.contentView = NSHostingView(rootView: Panel(model: Controller()))
        }
        win.setContentSize(NSSize(width: 946, height: 720))
        win.center()
        win.orderFrontRegardless()
        app.run()
    }
}
