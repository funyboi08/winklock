import AppKit
import QuartzCore

/// The Winklock character: a padlock with two eyes. It winks, and its shackle springs open.
/// Drawn entirely with shape layers, so it needs no image files and stays sharp at any size.
public final class Mascot: CALayer {
    public enum Mood { case looking, recognised, unlocked, failed }

    public enum Palette {
        public static let body = NSColor(srgbRed: 1.00, green: 0.80, blue: 0.32, alpha: 1)
        public static let open = NSColor(srgbRed: 0.42, green: 0.90, blue: 0.64, alpha: 1)
        public static let failed = NSColor(srgbRed: 1.00, green: 0.50, blue: 0.44, alpha: 1)
        public static let shackle = NSColor(srgbRed: 0.93, green: 0.92, blue: 0.98, alpha: 1)
        public static let ink = NSColor(srgbRed: 0.13, green: 0.10, blue: 0.24, alpha: 1)
    }

    private let art = CALayer()
    private let shackle = CAShapeLayer()
    private let body = CAShapeLayer()
    private let eyes = CALayer()
    private let leftEye = CAShapeLayer()
    private let rightEye = CAShapeLayer()
    private let wink = CAShapeLayer()
    private let mouth = CAShapeLayer()

    /// All coordinates below are on a 100 by 100 grid.
    public init(size: CGFloat, scale: CGFloat = 2) {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: size, height: size)
        art.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        art.position = CGPoint(x: size / 2, y: size / 2)
        art.transform = CATransform3DMakeScale(size / 100, size / 100, 1)
        addSublayer(art)

        let arch = CGMutablePath()
        arch.move(to: CGPoint(x: 31, y: 50))
        arch.addLine(to: CGPoint(x: 31, y: 70))
        arch.addArc(center: CGPoint(x: 50, y: 70), radius: 19, startAngle: .pi, endAngle: 0, clockwise: true)
        arch.addLine(to: CGPoint(x: 69, y: 50))
        shackle.path = arch
        shackle.fillColor = nil
        shackle.strokeColor = Palette.shackle.cgColor
        shackle.lineWidth = 9
        shackle.lineCap = .round
        // Pivots on its right leg, like a real padlock.
        shackle.bounds = art.bounds
        shackle.anchorPoint = CGPoint(x: 0.69, y: 0.55)
        shackle.position = CGPoint(x: 69, y: 55)

        body.path = CGPath(roundedRect: CGRect(x: 17, y: 6, width: 66, height: 56), cornerWidth: 19, cornerHeight: 19, transform: nil)
        body.fillColor = Palette.body.cgColor

        for (eye, x) in [(leftEye, 38.0), (rightEye, 62.0)] {
            eye.path = CGPath(roundedRect: CGRect(x: -4.5, y: -7.5, width: 9, height: 15), cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
            eye.fillColor = Palette.ink.cgColor
            eye.position = CGPoint(x: x, y: 38)
        }
        let lid = CGMutablePath()
        lid.move(to: CGPoint(x: -7, y: -2.5))
        lid.addQuadCurve(to: CGPoint(x: 7, y: -2.5), control: CGPoint(x: 0, y: 7))
        wink.path = lid
        wink.position = CGPoint(x: 62, y: 37)
        wink.opacity = 0
        mouth.path = Mascot.mouthPath(smiling: true)
        for line in [wink, mouth] {
            line.fillColor = nil
            line.strokeColor = Palette.ink.cgColor
            line.lineWidth = 4.2
            line.lineCap = .round
        }

        [leftEye, rightEye, wink].forEach(eyes.addSublayer)
        [shackle, body, eyes, mouth].forEach(art.addSublayer)
        for l in [shackle, body, leftEye, rightEye, wink, mouth] { l.contentsScale = scale * max(1, size / 100) }
    }

    override public init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows a mood. With `animated` false the final pose appears at once.
    public func set(_ mood: Mood, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        eyes.removeAnimation(forKey: "look")
        [leftEye, rightEye].forEach { $0.removeAnimation(forKey: "blink") }

        switch mood {
        case .looking:
            pose(open: false, color: Palette.body)
            guard animated else { return }
            let look = CAKeyframeAnimation(keyPath: "transform.translation.x")
            look.values = [0, -6, -6, 6, 6, 0]
            look.keyTimes = [0, 0.18, 0.42, 0.60, 0.84, 1]
            look.duration = 1.8
            look.repeatCount = .infinity
            look.calculationMode = .cubic
            eyes.add(look, forKey: "look")

        case .recognised:
            pose(open: false, color: Palette.body)
            guard animated else { return }
            let widen = CAKeyframeAnimation(keyPath: "transform.scale")
            widen.values = [1, 1.28, 1.12, 1]
            widen.duration = 0.45
            [leftEye, rightEye].forEach { $0.add(widen, forKey: "widen") }

        case .unlocked:
            pose(open: true, color: Palette.open)
            guard animated else { return }
            let close = CABasicAnimation(keyPath: "transform.scale.y")
            close.fromValue = 1
            close.toValue = 0.1
            close.duration = 0.10
            rightEye.add(close, forKey: "close")
            fade(rightEye, from: 1, to: 0, delay: 0.08, duration: 0.04)
            fade(wink, from: 0, to: 1, delay: 0.08, duration: 0.05)

            let spring = CASpringAnimation(keyPath: "transform")
            spring.fromValue = CATransform3DIdentity
            spring.toValue = Mascot.openShackle
            spring.damping = 11
            spring.stiffness = 260
            spring.mass = 0.8
            spring.beginTime = CACurrentMediaTime() + 0.12
            spring.fillMode = .backwards
            spring.duration = spring.settlingDuration
            shackle.add(spring, forKey: "open")

            let tint = CABasicAnimation(keyPath: "fillColor")
            tint.fromValue = Palette.body.cgColor
            tint.duration = 0.22
            tint.beginTime = CACurrentMediaTime() + 0.12
            tint.fillMode = .backwards
            body.add(tint, forKey: "tint")

            let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
            hop.values = [0, -3, 7, 0]
            hop.keyTimes = [0, 0.25, 0.6, 1]
            hop.duration = 0.42
            art.add(hop, forKey: "hop")

        case .failed:
            pose(open: false, color: Palette.failed, smiling: false)
            guard animated else { return }
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = [0, -9, 8, -6, 4, 0]
            shake.duration = 0.42
            art.add(shake, forKey: "shake")
        }
    }

    private static let openShackle = CATransform3DRotate(CATransform3DMakeTranslation(0, 9, 0), -0.38, 0, 0, 1)

    private static func mouthPath(smiling: Bool) -> CGPath {
        let p = CGMutablePath(), y: CGFloat = smiling ? 22 : 17
        p.move(to: CGPoint(x: 43, y: y))
        p.addQuadCurve(to: CGPoint(x: 57, y: y), control: CGPoint(x: 50, y: smiling ? 14 : 25))
        return p
    }

    private func pose(open: Bool, color: NSColor, smiling: Bool = true) {
        mouth.path = Mascot.mouthPath(smiling: smiling)
        shackle.transform = open ? Mascot.openShackle : CATransform3DIdentity
        body.fillColor = color.cgColor
        rightEye.opacity = open ? 0 : 1
        wink.opacity = open ? 1 : 0
    }

    private func fade(_ layer: CALayer, from: Float, to: Float, delay: Double, duration: Double) {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.beginTime = CACurrentMediaTime() + delay
        a.fillMode = .backwards
        layer.add(a, forKey: "fade")
    }

    /// Small one-colour version for the menu bar.
    public static func menuBarImage(paused: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.setAlpha(paused ? 0.45 : 1)
            c.setStrokeColor(.black)
            c.setLineWidth(1.7)
            c.setLineCap(.round)
            c.move(to: CGPoint(x: 5.6, y: 9))
            c.addLine(to: CGPoint(x: 5.6, y: 12.2))
            c.addArc(center: CGPoint(x: 9, y: 12.2), radius: 3.4, startAngle: .pi, endAngle: 0, clockwise: true)
            c.addLine(to: CGPoint(x: 12.4, y: 9))
            c.strokePath()
            c.addPath(CGPath(roundedRect: CGRect(x: 2.6, y: 1, width: 12.8, height: 9.8), cornerWidth: 3.4, cornerHeight: 3.4, transform: nil))
            c.fillPath()
            c.setBlendMode(.clear)
            c.addPath(CGPath(roundedRect: CGRect(x: 5.6, y: 4.6, width: 1.9, height: 3.2), cornerWidth: 0.95, cornerHeight: 0.95, transform: nil))
            c.fillPath()
            c.setLineWidth(1.3)
            c.move(to: CGPoint(x: 10.2, y: 5.6))
            c.addQuadCurve(to: CGPoint(x: 13, y: 5.6), control: CGPoint(x: 11.6, y: 7.6))
            c.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = paused ? "Winklock, paused" : "Winklock"
        return image
    }
}
