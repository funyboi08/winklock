import AppKit
import QuartzCore

/// A small winking face inside four corners: the button that starts face unlock.
final class FaceIcon: CALayer {
    init(size s: CGFloat, scale: CGFloat) {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: s, height: s)

        let corners = CGMutablePath(), arm = 0.22 * s, r = 0.20 * s
        for (x, y) in [(0.0, 0.0), (1, 0), (1, 1), (0, 1)] {
            let corner = CGPoint(x: x * s, y: y * s), dx: CGFloat = x == 0 ? 1 : -1, dy: CGFloat = y == 0 ? 1 : -1
            corners.move(to: CGPoint(x: corner.x, y: corner.y + dy * (r + arm * 0.5)))
            corners.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * r))
            corners.addQuadCurve(to: CGPoint(x: corner.x + dx * r, y: corner.y), control: corner)
            corners.addLine(to: CGPoint(x: corner.x + dx * (r + arm * 0.5), y: corner.y))
        }
        let face = CGMutablePath()
        face.move(to: CGPoint(x: 0.33 * s, y: 0.70 * s)); face.addLine(to: CGPoint(x: 0.33 * s, y: 0.56 * s))
        face.move(to: CGPoint(x: 0.59 * s, y: 0.61 * s))
        face.addQuadCurve(to: CGPoint(x: 0.75 * s, y: 0.61 * s), control: CGPoint(x: 0.67 * s, y: 0.72 * s))
        face.move(to: CGPoint(x: 0.31 * s, y: 0.36 * s))
        face.addQuadCurve(to: CGPoint(x: 0.69 * s, y: 0.36 * s), control: CGPoint(x: 0.50 * s, y: 0.18 * s))

        for (path, color) in [(corners, FaceRings.green), (face, NSColor(white: 1, alpha: 0.95))] {
            let line = CAShapeLayer()
            line.path = path
            line.fillColor = nil
            line.strokeColor = color.cgColor
            line.lineWidth = 0.075 * s
            line.lineCap = .round
            line.lineJoin = .round
            line.contentsScale = scale
            addSublayer(line)
        }
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }
}
