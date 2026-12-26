import CoreGraphics
import Foundation

/// One camera frame during enrolment.
public struct EnrolmentSample: Sendable {
    public var print: [Float]
    public var revision: UInt64
    public var quality: Float
    /// Head turn and nod in radians. Positive pitch is nodding down.
    public var yaw: Float
    public var pitch: Float
    public var faceWidth: CGFloat
    public var leftEye: Float
    public var rightEye: Float

    public init(print: [Float], revision: UInt64, quality: Float, yaw: Float, pitch: Float, faceWidth: CGFloat, leftEye: Float, rightEye: Float) {
        self.print = print
        self.revision = revision
        self.quality = quality
        self.yaw = yaw
        self.pitch = pitch
        self.faceWidth = faceWidth
        self.leftEye = leftEye
        self.rightEye = rightEye
    }
}

/// Learns one person's face: straight on, left and right. Moving round the circle then checks that
/// it is still the same person from every side, and the last step learns their closed eyes.
public struct Enrolment: Sendable {
    public enum Step: Int, CaseIterable, Sendable { case straight, left, right, circle, eyes, done }
    public enum Hint: Equatable, Sendable { case none, noFace, oneFaceOnly, comeCloser, moreLight, holdStill, lookStraight }

    /// Marks around the camera circle, clockwise from the top.
    public static let markCount = 72

    static let straightFrames = 14
    static let sideFrames = 7
    static let closuresNeeded = 2
    static let minQuality: Float = 0.20
    /// A head movement of this size, in radians, reaches the edge of the circle.
    static let fullYaw: Float = 0.18
    static let fullPitch: Float = 0.13

    public private(set) var step: Step = .straight
    public private(set) var hint: Hint = .none
    public private(set) var marks = [Bool](repeating: false, count: markCount)
    /// Where the face points, seen as in a mirror: x to the right, y up, 1 is the edge of the circle.
    public private(set) var direction = CGPoint.zero

    private var prints: [[Float]] = []
    private var revision: UInt64 = 0
    private var left: [Float] = []
    private var right: [Float] = []
    private var restYaw: [Float] = []
    private var restPitch: [Float] = []
    private var count = 0
    /// Which sign of yaw is this person's left. Learned when they are asked to turn left.
    private var leftSign: Float = 0
    private var lastAngle: Double?

    private var winkLows: [Float] = []
    private var blinkLows: [Float] = []
    private var closedFrames = 0
    private var unevenFrames = 0
    private var lowest: Float = 1
    private var lowestBoth: Float = 1

    public init() {}

    public var circleIsComplete: Bool { marks.allSatisfy { $0 } }
    public var closuresSeen: Int { min(winkLows.count + blinkLows.count, Self.closuresNeeded) }
    public var learnedWink: Bool { winkLows.count >= Self.closuresNeeded }

    /// The person is guided over the top first, then round the bottom.
    public var shouldLookUp: Bool { marks.indices.contains { isTop($0) && !marks[$0] } }

    public mutating func add(_ faces: [EnrolmentSample]) {
        guard step != .done else { return }
        guard let face = faces.max(by: { $0.faceWidth < $1.faceWidth }) else { hint = .noFace; return }
        guard !faces.contains(where: { $0.faceWidth < face.faceWidth && $0.faceWidth > face.faceWidth * 0.5 }) else { hint = .oneFaceOnly; return }
        guard face.faceWidth >= 0.14 else { hint = .comeCloser; return }

        if step != .straight { point(face) }
        if step == .eyes {
            guard hypot(direction.x, direction.y) < 1.4 else { hint = .lookStraight; return }
            hint = .none
            return watchEyes(face)
        }

        guard face.quality >= (step == .circle ? 0.12 : Self.minQuality) else { hint = .moreLight; return }
        let likeness = likeness(face)
        guard likeness >= (step == .circle ? 0.72 : 0.80) else { hint = .holdStill; return }
        hint = .none

        switch step {
        case .straight:
            guard abs(face.yaw) < 0.20 else { hint = .lookStraight; return }
            left.append(face.leftEye)
            right.append(face.rightEye)
            restYaw.append(face.yaw)
            restPitch.append(face.pitch)
            keep(face)
            if count >= Self.straightFrames { advance() }
        case .left, .right:
            guard (0.18...0.65).contains(abs(face.yaw)) else { return }
            if leftSign == 0 { leftSign = face.yaw < 0 ? -1 : 1 }
            guard (face.yaw * leftSign > 0) == (step == .left) else { return }
            keep(face)
            // Fills outwards from the middle of that side as the pictures come in.
            let reach = 45.0 * Double(count) / Double(Self.sideFrames)
            light(from: (step == .left ? 270 : 90) - reach, to: (step == .left ? 270 : 90) + reach)
            if count >= Self.sideFrames { advance() }
        case .circle:
            guard hypot(direction.x, direction.y) >= 1 else { lastAngle = nil; return }
            sweep()
            if circleIsComplete { advance() }
        case .eyes, .done: break
        }
    }

    /// For people who cannot move their head all the way round.
    public mutating func skipCircle() {
        guard step == .circle else { return }
        marks = marks.map { _ in true }
        advance()
    }

    /// For people whose wink or blink is not picked up. The usual values are used instead.
    public mutating func skipEyes() {
        if step == .eyes { step = .done }
    }

    /// The finished profile, or nil if enrolment is not complete.
    public var profile: FaceProfile? {
        guard step == .done, let look = averagePrint(prints) else { return nil }
        var closed = EyeBaseline.defaultClosedRatio
        let lows = learnedWink ? winkLows : winkLows + blinkLows
        if !lows.isEmpty {
            // Just under half way between this person's closed eye and their open eye.
            let low = lows.reduce(0, +) / Float(lows.count)
            let learned = low + 0.45 * (1 - low)
            // A blink is quick and the camera may miss its lowest point, so it can only make this stricter.
            closed = learnedWink ? learned : min(learned, closed)
        }
        return FaceProfile(looks: [look], revision: revision, eyes: EyeBaseline(left: median(left), right: median(right), closedRatio: closed))
    }

    // MARK: - Pieces

    /// Everyone in one enrolment must be the same person.
    private func likeness(_ face: EnrolmentSample) -> Float {
        guard let first = prints.first else { return 1 }
        guard face.revision == revision else { return -1 }
        guard prints.count >= 3, let mean = averagePrint(prints) else { return cosine(first, face.print) }
        return cosine(mean, face.print)
    }

    private mutating func keep(_ face: EnrolmentSample) {
        revision = face.revision
        prints.append(face.print)
        count += 1
    }

    private mutating func point(_ face: EnrolmentSample) {
        let turn = (face.yaw - median(restYaw)) / Self.fullYaw
        let nod = (face.pitch - median(restPitch)) / Self.fullPitch
        // Until left is known, assume the person is doing what they were asked to do.
        let x = leftSign == 0 ? -abs(turn) : -turn * leftSign
        direction = CGPoint(x: CGFloat(x), y: CGFloat(-nod))
    }

    /// Lights the marks the face points at, and those it passed since the last frame.
    private mutating func sweep() {
        let angle = atan2(Double(direction.x), Double(direction.y)) * 180 / .pi
        var from = angle
        if let last = lastAngle {
            let step = (angle - last + 540).truncatingRemainder(dividingBy: 360) - 180
            if abs(step) < 75 { from = angle - step }
        }
        lastAngle = angle
        light(from: min(from, angle) - 16, to: max(from, angle) + 16)
    }

    /// Degrees clockwise from the top.
    private mutating func light(from: Double, to: Double) {
        let size = 360 / Double(Self.markCount)
        for i in marks.indices where !marks[i] {
            let middle = (from + to) / 2, half = (to - from) / 2
            let away = abs((Double(i) * size - middle + 900).truncatingRemainder(dividingBy: 360) - 180)
            if away <= half + 0.01 { marks[i] = true }
        }
    }

    private func isTop(_ mark: Int) -> Bool { mark < Self.markCount / 4 || mark > Self.markCount * 3 / 4 }

    private mutating func watchEyes(_ face: EnrolmentSample) {
        let l = face.leftEye / max(median(left), 0.01), r = face.rightEye / max(median(right), 0.01)
        let low = min(l, r), high = max(l, r)
        if low < 0.70 {
            closedFrames += 1
            lowestBoth = min(lowestBoth, high)
            if high - low >= 0.25 {
                unevenFrames += 1
                lowest = min(lowest, low)
            }
        } else if low > 0.75 {
            // The eyes are open again. Was that a wink, a blink, or neither?
            if unevenFrames >= 2 {
                winkLows.append(lowest)
            } else if closedFrames > 0, closedFrames <= 20, lowestBoth < EyeBaseline.defaultClosedRatio {
                blinkLows.append(lowestBoth)
            }
            closedFrames = 0
            unevenFrames = 0
            lowest = 1
            lowestBoth = 1
            if closuresSeen >= Self.closuresNeeded { advance() }
        }
    }

    private mutating func advance() {
        count = 0
        lastAngle = nil
        step = Step(rawValue: step.rawValue + 1) ?? .done
    }
}
