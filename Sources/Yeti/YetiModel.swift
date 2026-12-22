import SceneKit
import SwiftUI

struct YetiModel: NSViewRepresentable {
    let muted: Bool
    let gain: Double
    let angle: Int
    var white: Bool = false
    var locked = false
    var inUse = false
    var detailed = false
    var lighting: YetiDraft?
    let onMute: () -> Void

    func makeNSView(context: Context) -> YetiStage { YetiStage(frame: .zero) }
    func updateNSView(_ view: YetiStage, context: Context) {
        view.onMute = onMute
        view.detailed = detailed
        view.update(white: white, muted: muted, gain: gain, angle: angle, locked: locked, inUse: inUse)
        view.ring.update(lighting)
    }
}

final class YetiStage: SCNView {
    var detailed = false
    let ring = YetiRing(radius: 33.55, height: 5)
    var onMute: (() -> Void)?
    private let orbit = SCNNode()
    private let camera = SCNNode()
    private let button = SCNNode()
    private let wheel = SCNNode()
    private let indicator = SCNNode()

    // The wheel status LED is a slim band between two rubber grips.
    private func attachIndicator(radius: CGFloat, width: CGFloat, center: SCNVector3) {
        let band = SCNTube(innerRadius: radius - width * 0.3, outerRadius: radius, height: width)
        band.radialSegmentCount = 80
        let led = SCNMaterial()
        led.lightingModel = .constant
        band.materials = [led]
        indicator.geometry = band
        indicator.name = "wheelLED"
        indicator.position = center
        indicator.eulerAngles.z = .pi / 2
        wheel.addChildNode(indicator)
    }
    private var model: SCNNode?
    private var finish: Bool?
    private var preset = -1
    private var errorLabel: NSTextField?
    private var start = CGPoint.zero
    private var rotation = SCNVector3Zero

    override init(frame: NSRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        let world = SCNScene()
        scene = world
        world.rootNode.addChildNode(orbit)
        orbit.position = SCNVector3(0, 0.113, -0.01)
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.zNear = 0.005
        camera.camera?.zFar = 2
        camera.position.z = 0.55
        orbit.addChildNode(camera)
        pointOfView = camera
        setAccessibilityLabel("Yeti GX. Drag to rotate or click the microphone’s mute button.")
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        camera.camera?.orthographicScale = Double(0.133 * max(1, 0.67 * bounds.height / max(bounds.width, 1)))
    }

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        rotation = orbit.eulerAngles
    }
    override func mouseDragged(with event: NSEvent) {
        let point = event.locationInWindow
        orbit.eulerAngles = SCNVector3(
            max(-1.45, min(1.45, rotation.x + (point.y - start.y) * 0.012)),
            rotation.y - (point.x - start.x) * 0.012, 0)
    }
    override func mouseUp(with event: NSEvent) {
        let p = event.locationInWindow
        if hypot(p.x - start.x, p.y - start.y) < 4,
            let hit = hitTest(convert(p, from: nil), options: nil).first,
            hit.node === button || hit.node.parent === button
        {
            onMute?()
        }
    }

    func update(white: Bool, muted: Bool, gain: Double, angle: Int, locked: Bool, inUse: Bool) {
        if white != finish {
            finish = white
            model?.removeFromParentNode()
            errorLabel?.removeFromSuperview()
            do {
                let root = try detailed ? loadDetailed(white: white) : load(white: white)
                scene?.rootNode.addChildNode(root)
                model = root
            } catch {
                NSLog("Yeti GX model: %@", error.localizedDescription)
                let label = NSTextField(wrappingLabelWithString: error.localizedDescription)
                label.frame = NSRect(x: 14, y: 20, width: 280, height: 110)
                addSubview(label)
                errorLabel = label
            }
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration =
            preset < 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.25
        if preset != angle {
            preset = angle
            let yaw: CGFloat = angle == 1 ? 0 : angle == 2 ? .pi : 0.92
            orbit.eulerAngles = SCNVector3(angle == 1 ? -0.62 : -0.17, yaw, 0)
        }
        wheel.eulerAngles.x = -CGFloat(gain) * .pi * 1.5
        indicator.geometry?.firstMaterial?.diffuse.contents =
            muted
            ? NSColor.systemRed
            : (locked ? NSColor.cyan : (inUse ? NSColor.systemGreen : NSColor.white))
        button.geometry?.firstMaterial?.emission.contents =
            muted ? NSColor.systemRed : NSColor(white: 0.16, alpha: 1)
        SCNTransaction.commit()
    }

    // An original, stylized desktop microphone. Dimensions below are millimeters.
    private func load(white: Bool) throws -> SCNNode {
        typealias V = SCNVector3
        let root = SCNNode()
        let stand = SCNNode()
        stand.scale = V(0.001, 0.001, 0.001)
        root.addChildNode(stand)
        let enamel = white ? NSColor(white: 0.89, alpha: 1) : NSColor(red: 0.18, green: 0.21, blue: 0.26, alpha: 1)
        let inset = NSColor(red: 0.05, green: 0.065, blue: 0.09, alpha: 1)
        let steel = NSColor(red: 0.32, green: 0.38, blue: 0.45, alpha: 1)
        let mint = NSColor(red: 0.21, green: 0.89, blue: 0.74, alpha: 1)
        let lilac = NSColor(red: 0.51, green: 0.55, blue: 0.96, alpha: 1)

        @discardableResult
        func add(
            _ parent: SCNNode, _ geometry: SCNGeometry, _ color: NSColor, _ point: V,
            _ node: SCNNode = SCNNode()
        ) -> SCNNode {
            let material = SCNMaterial()
            material.lightingModel = .blinn
            material.diffuse.contents = color
            material.specular.contents = NSColor(white: color == steel ? 0.46 : 0.18, alpha: 1)
            material.shininess = 0.4
            if color == mint || color == lilac { material.emission.contents = color.withAlphaComponent(0.5) }
            geometry.materials = [material]
            if geometry is SCNShape {
                let rotation = SCNMatrix4MakeRotation(-.pi / 2, 1, 0, 0)
                node.pivot = rotation
            }
            node.geometry = geometry
            node.position = point
            parent.addChildNode(node)
            return node
        }
        func disk(_ radius: CGFloat, _ height: CGFloat, _ bevel: CGFloat) -> SCNGeometry {
            let profile = NSBezierPath(
                ovalIn: NSRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            let rounded = SCNShape(path: profile, extrusionDepth: height)
            rounded.chamferRadius = min(bevel, height * 0.49)
            return rounded
        }
        func slab(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ bevel: CGFloat) -> SCNBox {
            SCNBox(width: x, height: y, length: z, chamferRadius: bevel)
        }
        // A single swept arm arcs out from the weighted base to the side pivot.
        add(stand, disk(51, 5, 2), inset, V(0, 3, 0))
        add(stand, disk(50, 7, 3), enamel, V(0, 8, 0))
        let arm = NSBezierPath()
        arm.move(to: NSPoint(x: -7, y: 11))
        arm.curve(
            to: NSPoint(x: 35, y: 127), controlPoint1: NSPoint(x: -7, y: 77), controlPoint2: NSPoint(x: 35, y: 64))
        arm.line(to: NSPoint(x: 35, y: 145))
        arm.line(to: NSPoint(x: 48, y: 145))
        arm.line(to: NSPoint(x: 48, y: 127))
        arm.curve(
            to: NSPoint(x: 7, y: 11), controlPoint1: NSPoint(x: 48, y: 63), controlPoint2: NSPoint(x: 7, y: 72))
        arm.close()
        let bracket = SCNShape(path: arm, extrusionDepth: 34)
        bracket.chamferRadius = 5
        add(stand, bracket, enamel, V(0, 0, 0)).pivot = SCNMatrix4Identity
        add(stand, disk(21, 18, 3), enamel, V(40, 145, 0)).eulerAngles.z = .pi / 2
        add(stand, disk(18, 3, 1), steel, V(49, 145, 0)).eulerAngles.z = .pi / 2
        add(stand, disk(16, 3, 1), enamel, V(51, 145, 0)).eulerAngles.z = .pi / 2
        add(stand, disk(2, 3, 1), steel, V(52, 145, 0)).eulerAngles.z = .pi / 2
        let head = SCNNode()
        head.position = V(0, 145, 0)
        head.eulerAngles.x = -0.70
        stand.addChildNode(head)
        add(head, disk(32, 69, 15), enamel, V(0, -11, 0))
        add(head, disk(26, 9, 4), mint, V(0, -43, 0))
        add(head, disk(21, 7, 3), inset, V(0, -47, 0))
        add(head, disk(33, 3, 1), steel, V(0, 19, 0))
        ring.node.position = V(0, -43, 0)
        ring.node.scale = V(0.8, 1.9, 0.8)
        head.addChildNode(ring.node)
        // Round the windscreen into the collar.
        let foam = NSColor(red: 0.11, green: 0.135, blue: 0.17, alpha: 1)
        add(head, SCNCapsule(capRadius: 32, height: 96), foam, V(0, 39, 0))
        add(head, SCNTorus(ringRadius: 32, pipeRadius: 0.6), steel, V(0, 22, 0))
        add(head, slab(12, 26, 3, 1.5), inset, V(0, 3, 31))
        for control in [button, wheel] {
            control.removeFromParentNode()
            for child in control.childNodes { child.removeFromParentNode() }
        }
        wheel.name = "wheel"
        wheel.position = V(0, 3, 29)
        wheel.scale = V(0.65, 1.14, 0.8)
        head.addChildNode(wheel)
        for side: CGFloat in [-1, 1] {
            add(wheel, disk(10, 6, 0), inset, V(side * 3.8, 0, 0)).eulerAngles.z = .pi / 2
            for i in 0..<24 {
                let a = CGFloat(i) * .pi / 12
                let rib = add(
                    wheel, slab(5.7, 1.1, 1.1, 0.5), steel,
                    V(side * 3.8, 9.8 * sin(a), 9.8 * cos(a)))
                rib.eulerAngles.x = -a
            }
        }
        attachIndicator(radius: 10.1, width: 1.5, center: SCNVector3Zero)
        button.name = "mute"
        add(head, slab(11, 11, 3, 1.5), steel, V(0, -19, 32), button)
        add(button, slab(1.4, 8, 1, 0.45), inset, V(0, 0, 2)).eulerAngles.z = .pi / 4
        add(button, slab(1.4, 8, 1, 0.45), inset, V(0, 0, 2)).eulerAngles.z = -.pi / 4
        for i in -2...2 {
            add(
                head, slab(2.7, 20 - 6 * CGFloat(abs(i)), 3, 1.3), i == 0 ? mint : lilac,
                V(CGFloat(i) * 5, -15, -31.8))
        }
        illuminate(root, white: white)
        return root
    }

    // Both Logitech USDZ exports group all parts into one geometry. Reuse
    // their UVs and split only the isolated mute cap and concentric wheel.
    private func loadDetailed(white: Bool) throws -> SCNNode {
        let file = white ? "Yetiwhite" : "Yetiblack"
        let url = try ModelAssets.verified(file + ".usdz")
        let asset = try SCNScene(url: url)
        let root = SCNNode()
        for child in asset.rootNode.childNodes { root.addChildNode(child) }
        guard let mic = root.childNode(withName: "Node3", recursively: true),
            let shape = mic.geometry, let material = shape.firstMaterial,
            let triangles = shape.elements.first, triangles.primitiveCount == 88092,
            triangles.primitiveType == .triangles, triangles.bytesPerIndex == 4
        else {
            throw NSError(
                domain: "HTLogi", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Unexpected Yeti GX geometry in \(file).usdz."])
        }
        func part(_ faces: [Range<Int>]) -> SCNGeometry {
            var data = Data()
            for range in faces {
                data.append(triangles.data.subdata(in: range.lowerBound * 12..<range.upperBound * 12))
            }
            let sub = SCNGeometryElement(
                data: data, primitiveType: .triangles, primitiveCount: data.count / 12, bytesPerIndex: 4)
            let geo = SCNGeometry(sources: shape.sources, elements: [sub])
            geo.materials = [material.copy() as! SCNMaterial]
            return geo
        }
        mic.geometry = part([0..<6076, 6796..<62886, 88006..<88092])
        button.geometry = part([6076..<6796])
        wheel.geometry = part([62886..<88006])
        let grip = SCNMaterial()
        grip.diffuse.contents = NSColor(white: 0.095, alpha: 1)
        grip.specular.contents = NSColor(white: 0.25, alpha: 1)
        wheel.geometry?.materials = [grip]
        wheel.position = SCNVector3(0, 0.164457, 0.011484)
        attachIndicator(radius: 0.01382, width: 0.00086, center: SCNVector3(-0.000069, 0.164457, 0.011484))
        wheel.pivot = SCNMatrix4MakeTranslation(0, 0.164457, 0.011484)
        for node in [button, wheel] {
            node.removeFromParentNode()
            mic.addChildNode(node)
        }
        button.name = "mute"
        wheel.name = "wheel"
        let mount = SCNNode()
        mount.position = SCNVector3(0, 0.1485, 0)
        mount.eulerAngles.x = -0.69
        mount.scale = SCNVector3(0.001, 0.001, 0.001)
        ring.fitDetailedHousing()
        ring.node.position = SCNVector3Zero
        mount.addChildNode(ring.node)
        mic.addChildNode(mount)
        illuminate(root, white: white)
        return root
    }

    private func illuminate(_ root: SCNNode, white: Bool) {
        func light(_ point: SCNVector3, _ color: NSColor, _ power: CGFloat) {
            let node = SCNNode()
            node.light = SCNLight()
            node.light?.type = .directional
            node.light?.intensity = power * (white ? 0.45 : 1.3)
            node.light?.color = color
            node.position = point
            node.look(at: SCNVector3Zero)
            root.addChildNode(node)
        }
        light(SCNVector3(1, 1, 1), .white, 950)
        light(SCNVector3(-1, 0.2, 0.8), NSColor(red: 0.57, green: 0.83, blue: 1, alpha: 1), 680)
        light(SCNVector3(0.7, 0.2, -1), NSColor(red: 0.55, green: 0.8, blue: 1, alpha: 1), 1100)
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = white ? 180 : 680
        root.addChildNode(ambient)
    }
}
