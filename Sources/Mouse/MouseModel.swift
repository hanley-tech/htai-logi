import SceneKit
import SwiftUI

struct MouseModel: NSViewRepresentable {
    let white: Bool
    let detailed: Bool
    let twin: TwinFrame
    let testing: Bool
    let units: Int
    let pressed: Set<Int>
    let selected: Int?
    let angle: Int
    let onSelect: (Int) -> Void

    func makeNSView(context: Context) -> MouseStage { MouseStage(frame: .zero, white: white, detailed: detailed) }
    func updateNSView(_ view: MouseStage, context: Context) {
        view.pick = onSelect
        view.testing = testing
        view.update(angle, pressed, selected, twin, units)
    }
}

final class MouseStage: SCNView {
    var testing = false
    private var parts = [Int: SCNNode]()
    private var previous = Set<Int>()
    private let stripe = SCNNode()
    private var lastScroll = 0
    private var roll: CGFloat = 0
    private let detailed: Bool
    private var axle: SCNVector3 { detailed ? SCNVector3(-0.0287885, 0.024805, 0) : SCNVector3(0, 25, -30) }
    var pick: ((Int) -> Void)?
    private let orbit = SCNNode()
    private let lens = SCNNode()
    private var surfaces = [(Int, SCNMaterial)]()
    private var current = -1
    private var down = CGPoint.zero
    private var yaw: CGFloat = 0
    private var pitch: CGFloat = 0
    private var origin = CGPoint.zero

    init(frame: NSRect, white: Bool = false, detailed: Bool = false) {
        self.detailed = detailed
        super.init(frame: frame, options: nil)
        scene = SCNScene()
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        let root = scene!.rootNode
        root.addChildNode(orbit)
        orbit.position = SCNVector3(0, 19, 0)
        lens.camera = SCNCamera()
        lens.camera?.usesOrthographicProjection = true
        lens.camera?.zFar = 600
        lens.position.z = 260
        orbit.addChildNode(lens)
        pointOfView = lens
        func light(_ p: SCNVector3, _ color: NSColor, _ power: CGFloat) {
            let node = SCNNode()
            node.light = SCNLight()
            node.light?.type = .directional
            node.light?.color = color
            node.light?.intensity = power * (white ? 0.48 : 1.15)
            node.position = p
            node.look(at: SCNVector3Zero)
            root.addChildNode(node)
        }
        light(SCNVector3(-70, 110, -65), .white, 920)
        light(SCNVector3(75, 28, 62), NSColor(red: 0.51, green: 0.77, blue: 1, alpha: 1), 1100)
        light(SCNVector3(-40, 20, 95), NSColor(red: 0.6, green: 0.89, blue: 1, alpha: 1), 430)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = white ? 150 : 620
        light(SCNVector3(-96, 35, 8), .white, white ? 240 : 950)
        root.addChildNode(fill)
        do { if detailed { try build(white) } else { abstractMouse(white) } } catch {
            NSLog("G502 X model: %@", error.localizedDescription)
            let label = NSTextField(wrappingLabelWithString: error.localizedDescription)
            label.frame = NSRect(x: 10, y: 20, width: 300, height: 100)
            addSubview(label)
        }
        setAccessibilityLabel("G502 X. Drag to rotate or click a button to inspect it.")
    }
    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        lens.camera?.orthographicScale = Double(78 * max(1, bounds.height / max(bounds.width, 1)))
    }
    override func mouseDown(with event: NSEvent) {
        guard !testing else { return }
        down = event.locationInWindow
        origin = CGPoint(x: yaw, y: pitch)
    }
    override func mouseDragged(with event: NSEvent) {
        guard !testing else { return }
        yaw = origin.x - (event.locationInWindow.x - down.x) * 0.013
        pitch = min(1.57, max(0.04, origin.y + (down.y - event.locationInWindow.y) * 0.012))
        orbit.eulerAngles = SCNVector3(-pitch, yaw, 0)
    }
    override func mouseUp(with event: NSEvent) {
        guard !testing else { return }
        let p = event.locationInWindow
        guard hypot(p.x - down.x, p.y - down.y) < 4,
            let hit = hitTest(convert(p, from: nil), options: nil).first, let name = hit.node.name,
            let id = Int(name)
        else { return }
        if id == 2 && abs(hit.worldCoordinates.x) > 2.25 {
            pick?(hit.worldCoordinates.x < 0 ? 6 : 7)
        } else {
            pick?(id)
        }
    }
    override func scrollWheel(with event: NSEvent) {
        if !testing { super.scrollWheel(with: event) }
    }
    func update(
        _ angle: Int, _ pressed: Set<Int>, _ selected: Int?, _ frame: TwinFrame = TwinFrame(), _ units: Int = 1
    ) {
        if current != angle {
            SCNTransaction.begin()
            SCNTransaction.animationDuration =
                current < 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.38
            current = angle
            (yaw, pitch) =
                angle == 1
                ? (0, 1.57) : angle == 2 ? (-1.57, 0.25) : (-0.88, 0.92)
            orbit.eulerAngles = SCNVector3(-pitch, yaw, 0)
            SCNTransaction.commit()
        }
        stripe.isHidden = !testing
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if previous != pressed || frame.scroll != lastScroll {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = reduce ? 0 : 0.045
            for (id, node) in parts where id != 2 {
                let travel: CGFloat = pressed.contains(id) && !reduce ? (detailed ? 0.0015 : 1.4) : 0
                node.position =
                    [3, 4, 5].contains(id)
                    ? (detailed ? SCNVector3(0, 0, -travel) : SCNVector3(travel, 0, 0)) : SCNVector3(0, -travel, 0)
            }
            let tilt: CGFloat = pressed.contains(6) ? 0.15 : pressed.contains(7) ? -0.15 : 0
            if !testing {
                roll = 0
            } else {
                roll += CGFloat(frame.scroll - lastScroll) * .pi / (12 * CGFloat(units))
            }
            if let wheel = parts[2] {
                wheel.position = SCNVector3(
                    axle.x, axle.y - (pressed.contains(2) && !reduce ? (detailed ? 0.0015 : 1.4) : 0), axle.z)
                wheel.eulerAngles =
                    reduce ? SCNVector3Zero : (detailed ? SCNVector3(tilt, 0, roll) : SCNVector3(-roll, 0, tilt))
            }
            SCNTransaction.commit()
            previous = pressed
            lastScroll = frame.scroll
        }
        for (id, mat) in surfaces {
            let down = pressed.contains(id) || (id == 2 && !pressed.isDisjoint(with: [6, 7]))
            let focus = selected == id || (id == 2 && [6, 7, 11, 12].contains(selected ?? -1))
            mat.diffuse.intensity = down || focus ? 0.22 : 1
            if id == 2 && frame.direction != 0 && !down {
                mat.emission.contents = frame.direction > 0 ? NSColor.systemMint : NSColor.systemBlue
            } else if down {
                mat.emission.contents = NSColor.systemOrange
            } else if focus {
                mat.emission.contents = NSColor(red: 0.04, green: 0.63, blue: 0.61, alpha: 1)
            } else {
                mat.emission.contents = NSColor(white: 0.065, alpha: 1)
            }
        }
    }

    // Logitech's corded G502 X USDZ groups hardware by material. Split the
    // connected button islands without changing the source normals or UVs.
    private func build(_ white: Bool) throws {
        let url = try ModelAssets.verified(white ? "White.usdz" : "G502X.usdz")
        let asset = try SCNScene(url: url)
        let root = asset.rootNode
        guard let shell = root.childNode(withName: white ? "Node16" : "mesh5", recursively: true),
            let body = shell.geometry, let original = body.firstMaterial,
            let element = body.elements.first, element.primitiveCount == 30927,
            element.bytesPerIndex == 4, element.primitiveType == .triangles,
            let wheel = root.childNode(withName: white ? "Node10" : "mesh3", recursively: true),
            let tire = wheel.geometry?.firstMaterial
        else {
            throw NSError(
                domain: "HTLogi", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "G502 X model layout changed. Check the bundled USB mouse asset."
                ])
        }
        root.enumerateChildNodes { node, _ in
            for m in node.geometry?.materials ?? [] {
                m.isDoubleSided = true
            }
        }
        wheel.pivot = SCNMatrix4MakeTranslation(axle.x, axle.y, axle.z)
        wheel.position = axle
        // A contrasting index mark keeps rotation legible on a dark tire.
        let line = SCNBox(width: 0.0016, height: 0.0005, length: 0.005, chamferRadius: 0.0002)
        line.firstMaterial?.diffuse.contents = NSColor.white
        line.firstMaterial?.emission.contents = NSColor.systemMint
        stripe.geometry = line
        stripe.position = SCNVector3(axle.x, axle.y + 0.0127, 0)
        stripe.name = "2"
        wheel.addChildNode(stripe)
        parts[2] = wheel
        wheel.name = "2"
        surfaces.append((2, tire))
        // G4 is the rear cap, G5 the front cap. Leave the triangular
        // insert between the paddle and G5 attached to the stationary shell.
        let groups: [Int: [ClosedRange<Int>]] = [
            0: [11662...13201], 1: [10122...11661], 3: [5094...5512], 4: [217...217, 3442...4623],
            5: [4624...5093], 8: [2851...3222], 9: [6817...7772], 10: [5513...6816],
        ]
        var remainder = IndexSet(integersIn: 0..<element.primitiveCount)
        func geometry(_ indices: IndexSet, _ material: SCNMaterial) -> SCNGeometry {
            var data = Data()
            for range in indices.rangeView {
                data.append(element.data.subdata(in: (range.lowerBound * 12)..<(range.upperBound * 12)))
            }
            let subset = SCNGeometryElement(
                data: data, primitiveType: .triangles, primitiveCount: indices.count, bytesPerIndex: 4)
            let geometry = SCNGeometry(sources: body.sources, elements: [subset])
            geometry.materials = [material]
            return geometry
        }
        for (id, ranges) in groups {
            var faces = IndexSet()
            for range in ranges { faces.insert(integersIn: range) }
            remainder.subtract(faces)
            let material = original.copy() as! SCNMaterial
            let part = SCNNode(geometry: geometry(faces, material))
            part.name = String(id)
            parts[id] = part
            shell.addChildNode(part)
            surfaces.append((id, material))
        }
        shell.geometry = geometry(remainder, original)
        let holder = SCNNode()
        holder.eulerAngles.y = -.pi / 2
        let factor: CGFloat = white ? 1000 : 10
        holder.scale = SCNVector3(factor, factor, factor)
        for child in root.childNodes { holder.addChildNode(child) }
        scene!.rootNode.addChildNode(holder)
    }
}

// A loft through hand-drawn cross sections. All coordinates are millimeters.
// Rounded superellipses keep the flanks nearly vertical for the thumb switches.
extension MouseStage {
    private func abstractMouse(_ white: Bool) {
        let root = scene!.rootNode
        let shell = white ? NSColor(white: 0.85, alpha: 1) : NSColor(red: 0.16, green: 0.19, blue: 0.24, alpha: 1)
        let rubber = NSColor(white: 0.075, alpha: 1)
        let cap = white ? NSColor.white : NSColor(red: 0.24, green: 0.28, blue: 0.35, alpha: 1)
        let alloy = NSColor(red: 0.39, green: 0.55, blue: 0.65, alpha: 1)
        @discardableResult
        func add(
            _ shape: SCNGeometry, _ color: NSColor, _ id: Int? = nil,
            at point: SCNVector3 = SCNVector3Zero, parent: SCNNode? = nil
        ) -> SCNNode {
            let node = SCNNode(geometry: shape)
            let mat = SCNMaterial()
            mat.diffuse.contents = color
            mat.specular.contents = NSColor(white: 0.22, alpha: 1)
            mat.shininess = 0.45
            shape.materials = [mat]
            node.position = point
            if let id {
                if parts[id] == nil {
                    let mount = SCNNode()
                    root.addChildNode(mount)
                    parts[id] = mount
                }
                node.name = String(id)
                surfaces.append((id, mat))
            }
            (parent ?? id.flatMap { parts[$0] } ?? root).addChildNode(node)
            return node
        }
        @discardableResult func pad(
            _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat, _ h: CGFloat, _ l: CGFloat,
            _ color: NSColor, _ id: Int? = nil
        ) -> SCNNode {
            add(
                SCNBox(width: w, height: h, length: l, chamferRadius: min(w, h, l) * 0.36),
                color, id, at: SCNVector3(x, y, z))
        }
        // Longitudinal position, half width, bottom and crown.
        typealias Section = (Float, Float, Float, Float)
        func loft(
            _ rows: [Section], _ color: NSColor, _ id: Int? = nil, side: Float = 0, offset: Float = 0,
            rake: Float = 0
        ) {
            var vertices = [SIMD3<Float>]()
            var normals = [SIMD3<Float>]()
            var indices = [Int32]()
            let count = 40
            func curve(_ v: Float) -> Float { copysign(sqrt(abs(v)), v) }
            for (z, w, b, t) in rows {
                for i in 0..<count {
                    let a = Float(i) * 2 * Float.pi / Float(count)
                    let x = w * curve(cos(a))
                    let center = side == 0 ? 0 : side * (w + 5.9)
                    let u = x / w
                    let arch = (t + b + (t - b) * curve(sin(a))) / 2
                    let taper = min(1, max(0, (64 - z) / 24))
                    let contour = rake * taper * (u * u * 2.3 + u * 1.6)
                    let sweep: Float = side == 0 ? -rake * taper * u * 4 : abs(u + side) * 1.1
                    vertices.append([x + center + offset, arch - contour, z + sweep])
                }
            }
            for row in rows.indices {
                for i in 0..<count {
                    let k = row * count + i
                    let next = row * count + (i + 1) % count
                    let tangent = vertices[next] - vertices[row * count + (i + count - 1) % count]
                    let along =
                        vertices[min(row + 1, rows.count - 1) * count + i] - vertices[max(0, row - 1) * count + i]
                    normals.append(simd_normalize(simd_cross(tangent, along)))
                    if row > 0 {
                        indices += [k - count, next - count, k, k, next - count, next].map(Int32.init)
                    }
                }
            }
            let end = vertices.count - count
            for i in 1..<(count - 1) {
                indices += [0, i + 1, i, end, end + i, end + i + 1].map(Int32.init)
            }
            let geo = SCNGeometry(
                sources: [
                    SCNGeometrySource(vertices: vertices.map { SCNVector3($0) }),
                    SCNGeometrySource(normals: normals.map { SCNVector3($0) }),
                ], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
            add(geo, color, id)
        }
        loft(
            [
                (-62, 19, 5, 12), (-59, 24, 2, 15), (-48, 26, 1, 20), (-25, 28, 1, 26), (0, 28, 1, 32),
                (21, 32, 1, 32), (39, 29, 1, 28), (53, 25, 2, 21), (61, 16, 4, 13), (63, 8, 6, 10),
            ], rubber)
        loft(
            [
                (-7, 27, 29, 35), (2, 29, 27, 38), (14, 31, 26, 41), (21, 32, 25, 42), (30, 32, 22, 40),
                (40, 31, 15, 36), (51, 28, 9, 29), (58, 24, 5, 21), (62, 18, 3, 15), (65, 10, 3, 10),
                (66, 3, 4, 7),
            ], shell, offset: 1, rake: 1)
        for side: Float in [-1, 1] {
            loft(
                [
                    (-64, 8, 10, 16), (-61, 9.5, 8, 19), (-54, 10, 10, 23), (-36, 11, 16, 29),
                    (-20, 11.5, 22, 34), (-9, 11.5, 26, 36),
                ], cap, side < 0 ? 0 : 1, side: side)
        }
        pad(-30, 26, 15, 6, 6, 19, cap, 3).eulerAngles.x = -0.12
        pad(-29, 24, -4, 7, 6, 17, cap, 5).eulerAngles.x = -0.14
        pad(-29, 22, -21, 5, 6, 15, shell).eulerAngles.x = -0.18
        pad(-30, 14, -16, 7, 13, 14, cap, 4).eulerAngles.x = -0.26
        loft(
            [
                (-28, 2, 2, 4), (-16, 10, 1, 5), (-6, 15, 1, 5), (4, 19, 1, 5), (25, 18, 1, 6),
                (35, 13, 1, 8), (44, 6, 1, 11), (51, 2, 2, 9),
            ], shell, offset: -25)
        loft(
            [
                (-21, 4, 4, 9), (-9, 8, 4, 13), (6, 11, 4, 17), (24, 11, 3, 22), (35, 10, 3, 21), (43, 7, 3, 17),
                (50, 3, 4, 12),
            ],
            rubber, offset: -24)
        pad(-26, 29, -22, 6, 5, 14, shell, 9).eulerAngles.x = -0.3
        pad(-25, 24, -38, 6, 5, 15, shell, 10).eulerAngles.x = -0.3
        pad(0, 34, -10, 9, 5, 11, alloy, 8)
        let cable = add(SCNCylinder(radius: 1.6, height: 17), shell, at: SCNVector3(0, 9, -69))
        cable.eulerAngles.x = .pi / 2
        loft(
            [
                (-64, 6, 9, 16), (-53, 6, 12, 23), (-41, 6, 17, 27), (-30, 6, 17, 28), (-19, 6, 22, 32),
                (-5, 6, 25, 35),
            ], rubber)
        let tire = add(SCNCylinder(radius: 10, height: 9), rubber, 2)
        tire.eulerAngles.z = .pi / 2
        parts[2]?.position = axle
        for i in 0..<24 {
            let a = CGFloat(i) * .pi / 12
            let ridge = pad(0, 10 * cos(a), 10 * sin(a), 8, 0.8, 1.1, i == 0 ? .white : alloy, 2)
            ridge.eulerAngles.x = a
        }
    }
}
