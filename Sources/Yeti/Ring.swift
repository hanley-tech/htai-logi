import SceneKit
import SwiftUI

/// A thin sleeve aligned with local Y. Draft changes never send HID commands.
final class YetiRing {
    let node = SCNNode()
    private let material = SCNMaterial()
    private var current: YetiDraft?
    private static let animation = "lighting"

    init(radius: CGFloat, height: CGFloat) {
        let tube = SCNTube(innerRadius: radius * 0.97, outerRadius: radius, height: height)
        tube.radialSegmentCount = 120
        material.lightingModel = .constant
        tube.materials = [material]
        node.geometry = tube
        node.isHidden = true
    }

    // Follow the curved diffuser at the base without covering the end cap.
    func fitDetailedHousing() {
        let profile: [(CGFloat, CGFloat)] = [(-45.5, 17.4), (-42, 21.8), (-38, 25.6), (-34, 28), (-31, 29.6)]
        var points = [SCNVector3]()
        var uv = [CGPoint]()
        var indices = [Int32]()
        for (row, sample) in profile.enumerated() {
            for i in 0...96 {
                let u = CGFloat(i) / 96
                let angle = u * .pi * 2
                let k = Int32(points.count)
                points.append(SCNVector3(sample.1 * sin(angle), sample.0, sample.1 * cos(angle)))
                uv.append(CGPoint(x: u, y: 0.5))
                if row > 0 && i > 0 {
                    indices += [k - 98, k - 97, k, k - 98, k, k - 1]
                }
            }
        }
        let shape = SCNGeometry(
            sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(textureCoordinates: uv)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        shape.materials = [material]
        node.geometry = shape
    }

    func update(_ draft: YetiDraft?) {
        guard current != draft else { return }
        current = draft
        node.removeAction(forKey: Self.animation)
        node.isHidden = draft == nil
        guard let draft else { return }
        let base = NSColor(draft.color).usingColorSpace(.sRGB)
        if draft.effect == .wave {
            material.diffuse.wrapS = .repeat
            material.diffuse.contents = Self.spectrum(draft)
        }
        func draw(_ phase: Double, on material: SCNMaterial) {
            if draft.effect == .wave {
                material.diffuse.contentsTransform = SCNMatrix4MakeTranslation(phase, 0, 0)
            } else {
                material.diffuse.contentsTransform = SCNMatrix4Identity
                material.diffuse.contents = draft.shade(phase: phase, base: base)
            }
        }
        draw(0, on: material)
        guard draft.animates else { return }
        let loop = SCNAction.customAction(duration: draft.seconds) { [material] _, elapsed in
            draw(elapsed / draft.seconds, on: material)
        }
        node.runAction(.repeatForever(loop), forKey: Self.animation)
    }

    private static func spectrum(_ draft: YetiDraft) -> CGImage {
        let width = 256
        let ctx = CGContext(
            data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for x in 0..<width {
            ctx.setFillColor(draft.shade(phase: Double(x) / Double(width), base: nil).cgColor)
            ctx.fill(CGRect(x: x, y: 0, width: 1, height: 1))
        }
        return ctx.makeImage()!
    }
}
