import AppKit
import QuartzCore
import simd

/// Two glowing rings that tumble around each other like a gyroscope while Winklock looks for you.
/// On success they settle into one flat circle and a tick draws itself inside.
final class FaceRings: CALayer {
    enum Mood { case still, spinning, done, failed }

    static let green = NSColor(srgbRed: 0.56, green: 0.89, blue: 0.51, alpha: 1)
    static let red = NSColor(srgbRed: 1.00, green: 0.42, blue: 0.38, alpha: 1)

    private static let period = 1.7
    private static let copies = 18

    private let radius: CGFloat
    /// Two sharp rings, and behind them the same two rings again as a soft motion trail.
    private let rings = [CAShapeLayer(), CAShapeLayer()]
    private let trail = CAReplicatorLayer()
    private let trailRings = [CAShapeLayer(), CAShapeLayer()]
    private let mark = CAShapeLayer()
    private lazy var flat = Self.projected(matrix_identity_double3x3, radius: radius)

    init(radius: CGFloat, scale: CGFloat) {
        self.radius = radius
        super.init()
        // Each copy runs slightly behind the one before it and is fainter.
        trail.instanceCount = Self.copies
        trail.instanceDelay = 0.008
        trail.instanceAlphaOffset = -1 / Float(Self.copies)
        trail.opacity = 0
        addSublayer(trail)
        for ring in rings + trailRings {
            ring.path = flat
            ring.fillColor = nil
            ring.lineWidth = 3.4
            ring.contentsScale = scale
        }
        for ring in rings {
            ring.shadowOffset = .zero
            ring.shadowRadius = 4
            ring.shadowOpacity = 0.45
            addSublayer(ring)
        }
        trailRings.forEach(trail.addSublayer)
        mark.fillColor = nil
        mark.lineWidth = 4.2
        mark.lineCap = .round
        mark.lineJoin = .round
        mark.contentsScale = scale
        mark.strokeEnd = 0
        addSublayer(mark)
        colour(Self.green)
    }

    override init(layer: Any) {
        radius = (layer as? FaceRings)?.radius ?? 0
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func set(_ mood: Mood, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        switch mood {
        case .still:
            // Nothing may keep moving while the rings are out of sight.
            for ring in rings + trailRings { ring.removeAllAnimations() }
            trail.opacity = 0
            mark.strokeEnd = 0
            mark.removeAllAnimations()
        case .spinning:
            colour(Self.green)
            mark.strokeEnd = 0
            mark.removeAllAnimations()
            guard animated, rings[0].animation(forKey: "spin") == nil else { return }
            trail.opacity = 0.22
            for (i, ring) in (rings + trailRings).enumerated() {
                ring.removeAllAnimations()
                ring.add(tumble(i % 2), forKey: "spin")
            }
        case .done:
            settle(animated)
            draw(tick, animated)
        case .failed:
            settle(animated)
            colour(Self.red)
            draw(cross, animated)
            guard animated else { return }
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = [0, -10, 9, -7, 5, 0]
            shake.duration = 0.45
            shake.beginTime = CACurrentMediaTime() + 0.12
            add(shake, forKey: "shake")
        }
    }

    // MARK: - Motion

    /// Whole turns per loop, so the end of the loop meets its start.
    private func tumble(_ ring: Int) -> CAAnimation {
        let steps = 72
        let a = CAKeyframeAnimation(keyPath: "path")
        a.values = (0...steps).map { step -> CGPath in
            let t = 2 * Double.pi * Double(step) / Double(steps)
            let turn = ring == 0
                ? Self.rotation(.init(0, 0, 1), t) * Self.rotation(.init(1, 0, 0), 2 * t + 1.0)
                : Self.rotation(.init(0, 0, 1), 0.9 - t) * Self.rotation(.init(0, 1, 0), 2 * t + 1.9)
            return Self.projected(turn, radius: radius)
        }
        a.duration = Self.period
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        return a
    }

    private func settle(_ animated: Bool) {
        if animated, trail.opacity > 0 {
            let vanish = CABasicAnimation(keyPath: "opacity")
            vanish.fromValue = trail.opacity
            vanish.duration = 0.16
            trail.add(vanish, forKey: "vanish")
        }
        trail.opacity = 0
        for ring in rings + trailRings {
            let now = ring.presentation()?.path ?? ring.path
            ring.removeAnimation(forKey: "spin")
            guard animated else { continue }
            let a = CABasicAnimation(keyPath: "path")
            a.fromValue = now
            a.toValue = now.map(circle(nearest:)) ?? flat
            a.duration = 0.34
            a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.2, 1)
            a.fillMode = .backwards
            ring.add(a, forKey: "settle")
        }
    }

    private func draw(_ path: CGPath, _ animated: Bool) {
        mark.path = path
        mark.strokeEnd = 1
        guard animated else { return }
        let a = CABasicAnimation(keyPath: "strokeEnd")
        a.fromValue = 0
        a.duration = 0.26
        a.beginTime = CACurrentMediaTime() + 0.26
        a.fillMode = .backwards
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        mark.add(a, forKey: "draw")
    }

    private func colour(_ color: NSColor) {
        for ring in rings + trailRings {
            ring.strokeColor = color.cgColor
            ring.shadowColor = color.cgColor
        }
        mark.strokeColor = color.cgColor
    }

    // MARK: - Shapes

    private var tick: CGPath {
        let p = CGMutablePath(), r = radius
        p.move(to: CGPoint(x: -0.36 * r, y: -0.02 * r))
        p.addLine(to: CGPoint(x: -0.09 * r, y: -0.32 * r))
        p.addLine(to: CGPoint(x: 0.38 * r, y: 0.31 * r))
        return p
    }

    private var cross: CGPath {
        let p = CGMutablePath(), d = 0.27 * radius
        p.move(to: CGPoint(x: -d, y: d)); p.addLine(to: CGPoint(x: d, y: -d))
        p.move(to: CGPoint(x: d, y: d)); p.addLine(to: CGPoint(x: -d, y: -d))
        return p
    }

    private static func rotation(_ axis: SIMD3<Double>, _ angle: Double) -> simd_double3x3 {
        simd_double3x3(simd_quatd(angle: angle, axis: axis))
    }

    /// A circle turned in space, seen from the front. Drawing the outline, rather than tilting a flat
    /// picture, keeps the line equally thick all the way round.
    private static func projected(_ turn: simd_double3x3, radius: CGFloat) -> CGPath {
        ellipse(CGPoint(x: turn.columns.0.x * radius, y: turn.columns.0.y * radius),
                CGPoint(x: turn.columns.1.x * radius, y: turn.columns.1.y * radius))
    }

    /// The ellipse through `u` and `v`, a quarter turn apart. Always the same four curves in the same
    /// order, so anything between two of these is an ellipse too.
    private static func ellipse(_ u: CGPoint, _ v: CGPoint) -> CGPath {
        let k = 0.5522847498
        func at(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: a * u.x + b * v.x, y: a * u.y + b * v.y) }
        let p = CGMutablePath()
        p.move(to: at(1, 0))
        p.addCurve(to: at(0, 1), control1: at(1, k), control2: at(k, 1))
        p.addCurve(to: at(-1, 0), control1: at(-k, 1), control2: at(-1, k))
        p.addCurve(to: at(0, -1), control1: at(-1, -k), control2: at(-k, -1))
        p.addCurve(to: at(1, 0), control1: at(k, -1), control2: at(1, -k))
        p.closeSubpath()
        return p
    }

    /// The full circle whose points are closest to this ellipse's, so the ring opens up instead of folding.
    private func circle(nearest path: CGPath) -> CGPath {
        var u = CGPoint(x: radius, y: 0), v = CGPoint(x: 0, y: radius), curves = 0
        path.applyWithBlock { element in
            let e = element.pointee
            if e.type == .moveToPoint { u = e.points[0] }
            if e.type == .addCurveToPoint { if curves == 0 { v = e.points[2] }; curves += 1 }
        }
        let mirrored: CGFloat = u.x * v.y - u.y * v.x < 0 ? -1 : 1
        let angle = atan2(u.y - mirrored * v.x, u.x + mirrored * v.y)
        return Self.ellipse(CGPoint(x: radius * cos(angle), y: radius * sin(angle)),
                            CGPoint(x: -mirrored * radius * sin(angle), y: mirrored * radius * cos(angle)))
    }
}
