import SceneKit

@main struct ModelPreview {
    @MainActor static func main() throws {
        let detailed = CommandLine.arguments.contains("--detailed")
        let size = NSSize(width: 900, height: 900)
        let frame = NSRect(origin: .zero, size: size)
        func capture(_ stage: SCNView, _ name: String) throws {
            guard stage.subviews.compactMap({ $0 as? NSTextField }).isEmpty else {
                throw Failure("Cannot load \(name). Check the model files with ./fetch-models.sh --verify.")
            }
            SCNTransaction.flush()
            let renderer = SCNRenderer(device: nil, options: nil)
            renderer.scene = stage.scene
            renderer.pointOfView = stage.pointOfView
            let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
            let path = "build/\(detailed ? "local" : "abstract")-\(name).png"
            try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: path))
        }
        for white in [false, true] {
            let finish = white ? "white" : "black"
            let mouse = MouseStage(frame: frame, white: white, detailed: detailed)
            try checkThumbButtons(mouse)
            mouse.update(0, [], 2)
            mouse.pointOfView?.camera?.orthographicScale = 67
            try capture(mouse, "mouse-\(finish)")
            try checkMirrorRotation(mouse)
            let mic = YetiStage(frame: frame)
            mic.detailed = detailed
            mic.update(white: white, muted: false, gain: 0.5, angle: 0, locked: false, inUse: true)
            mic.ring.update(YetiDraft(effect: .wave, reduceMotion: true))
            mic.pointOfView?.camera?.orthographicScale = 0.125
            try capture(mic, "mic-\(finish)")
            mic.ring.update(nil)
            let mutedStage = YetiStage(frame: frame)
            mutedStage.detailed = detailed
            mutedStage.update(white: white, muted: true, gain: 0.5, angle: 1, locked: false, inUse: false)
            SCNTransaction.flush()
            guard let led = mutedStage.scene?.rootNode.childNode(withName: "wheelLED", recursively: true),
                let tube = led.geometry as? SCNTube, tube.height < tube.outerRadius * 0.16,
                tube.firstMaterial?.diffuse.contents as? NSColor == NSColor.systemRed
            else {
                throw Failure("Mute must turn only the slim wheel indicator red.")
            }
            mutedStage.pointOfView?.camera?.orthographicScale = 0.13
            try capture(mutedStage, "mute-\(finish)")
            precondition(mic.ring.node.isHidden && !mic.ring.node.hasActions)
        }
    }
}
