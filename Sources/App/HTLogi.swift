import SwiftUI

@main struct Logi: App {
    @StateObject var model = Controller()
    @Environment(\.openWindow) var openWindow
    var body: some Scene {
        Window("HT Logi", id: "mouse") { Panel(model: model) }
            .defaultSize(width: 946, height: 750)
            .windowResizability(.contentMinSize)
        MenuBarExtra("HT Logi", systemImage: "computermouse") {
            ForEach([false, true], id: \.self) { mic in
                Button(mic ? "Yeti GX" : "G502 X") {
                    model.microphone = mic
                    openWindow(id: "mouse")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            if let issue = model.issue { Text(issue) }
            Divider()
            ForEach(model.favorites, id: \.self) { n in
                Button("\(String(n)) DPI") { model.run(.dpi(n)) }.disabled(model.busy)
            }
            Divider()
            Button("Quit HT Logi") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}
