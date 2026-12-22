import AppKit

@main struct Icon {
    @MainActor static func main() throws {
        let icon = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { rect in
            func color(_ hex: Int) -> NSColor {
                NSColor(
                    srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
            }
            func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
                NSBezierPath(
                    roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
            }
            func glow(_ tint: NSColor, _ blur: CGFloat, _ offset: CGFloat = 0) {
                let shadow = NSShadow()
                shadow.shadowOffset = NSSize(width: 0, height: offset)
                shadow.shadowBlurRadius = blur
                shadow.shadowColor = tint
                shadow.set()
            }
            NSGraphicsContext.saveGraphicsState()
            let tile = pill(98, 98, 828, 828, 190)
            glow(.black.withAlphaComponent(0.38), 28, -14)
            color(0x0C2036).setFill()
            tile.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGradient(colors: [color(0x236182), color(0x10253A), color(0x080F21)])!.draw(in: tile, angle: -62)
            color(0x528DA3).withAlphaComponent(0.6).setStroke()
            tile.lineWidth = 6
            tile.stroke()
            NSGraphicsContext.saveGraphicsState()
            glow(color(0x14E3CF).withAlphaComponent(0.55), 44)
            let shell = pill(318, 211, 388, 602, 194)
            shell.lineWidth = 56
            color(0x75FFE1).setStroke()
            shell.stroke()
            NSGraphicsContext.restoreGraphicsState()
            let rim = shell.copy() as! NSBezierPath
            rim.lineWidth = 49
            color(0xD9FFFA).setStroke()
            rim.stroke()
            color(0x7BFFE3).setFill()
            pill(482, 601, 60, 135, 30).fill()
            let bars: [CGFloat] = [48, 126, 215, 97, 182, 308, 144, 232, 84, 174, 241, 126, 48]
            NSGraphicsContext.saveGraphicsState()
            glow(color(0x0E1E31), 15)
            for (i, h) in bars.enumerated() {
                let bar = pill(512 + CGFloat(i - 6) * 53 - 18, 441 - h / 2, 36, h, 18)
                color(0x0B1E31).setStroke()
                bar.lineWidth = 16
                bar.stroke()
                NSGraphicsContext.saveGraphicsState()
                bar.addClip()
                NSGradient(starting: color(0x85A0FF), ending: color(0x36FFCE))!
                    .draw(from: NSPoint(x: 0, y: 285), to: NSPoint(x: 0, y: 600), options: [])
                NSGraphicsContext.restoreGraphicsState()
            }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        for side in [16, 32, 128, 256, 512] {
            for scale in 1...2 {
                let n = side * scale
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                icon.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
                NSGraphicsContext.restoreGraphicsState()
                let name = "build/Logi.iconset/icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
            }
        }
    }
}
