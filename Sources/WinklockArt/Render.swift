import AppKit
import QuartzCore

/// Still renders, used to build the app icon and README pictures.
public enum Render {
    public static func icon(pixels: Int) -> CGImage? {
        let s = CGFloat(pixels)
        return draw(width: pixels, height: pixels) { c in
            // macOS icon grid: an 824 pt tile on a 1024 pt canvas.
            let tile = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
            c.addPath(CGPath(roundedRect: tile, cornerWidth: s * 185 / 1024, cornerHeight: s * 185 / 1024, transform: nil))
            c.clip()
            let colors = [CGColor(srgbRed: 0.33, green: 0.27, blue: 0.68, alpha: 1), CGColor(srgbRed: 0.15, green: 0.11, blue: 0.36, alpha: 1)]
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])!,
                                 start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
            let size = s * 0.60
            let mascot = Mascot(size: size, scale: 1)
            mascot.set(.unlocked, animated: false)
            // Keep the unlocked pose but in the brand yellow.
            mascot.recolour(Mascot.Palette.body)
            c.translateBy(x: (s - size) / 2, y: (s - size) / 2 - s * 0.012)
            mascot.render(in: c)
        }
    }

    public static func moods(pixels: Int) -> CGImage? {
        let moods: [Mascot.Mood] = [.looking, .recognised, .unlocked, .failed]
        return draw(width: pixels * moods.count, height: pixels) { c in
            c.setFillColor(.black)
            c.fill(CGRect(x: 0, y: 0, width: pixels * moods.count, height: pixels))
            for (i, mood) in moods.enumerated() {
                let size = CGFloat(pixels) * 0.7
                let m = Mascot(size: size, scale: 1)
                m.set(mood, animated: false)
                c.saveGState()
                c.translateBy(x: CGFloat(i * pixels) + CGFloat(pixels) * 0.15, y: CGFloat(pixels) * 0.12)
                m.render(in: c)
                c.restoreGState()
            }
        }
    }

    private static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(c)
        return c.makeImage()
    }
}

extension Mascot {
    func recolour(_ color: NSColor) {
        for case let shape as CAShapeLayer in sublayers?.first?.sublayers ?? [] where shape.fillColor == Palette.open.cgColor {
            shape.fillColor = color.cgColor
        }
    }
}
