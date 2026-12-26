import CoreGraphics
import Foundation

/// One face in one camera frame, already compared with the owner's profile.
public struct FaceSample: Sendable {
    public var box: CGRect
    public var similarity: Float
    public var quality: Float
    public var leftEye: Float
    public var rightEye: Float
    /// Eyes-to-mouth distance over the distance between the eyes.
    public var shape: Float
    /// Light and dark detail around each eye.
    public var leftDetail: Float
    public var rightDetail: Float

    public init(box: CGRect, similarity: Float, quality: Float, leftEye: Float, rightEye: Float,
                shape: Float = 1, leftDetail: Float = 1, rightDetail: Float = 1) {
        self.box = box
        self.similarity = similarity
        self.quality = quality
        self.leftEye = leftEye
        self.rightEye = rightEye
        self.shape = shape
        self.leftDetail = leftDetail
        self.rightDetail = rightDetail
    }
}

public enum ScanOutcome: String, Codable, Sendable {
    case unlocked
    /// A clear face was visible, but it was not the owner.
    case stranger
    /// The owner was recognised but never winked or blinked.
    case noWink
    case noFace
    case cameraUnavailable
    case engineUnavailable
}

/// Decides, frame by frame, whether to unlock.
///
/// Rules:
/// 1. Several frames in a row must match the owner with both eyes open.
/// 2. The face must be tracked without a gap or jump. A gap, a jump or one clearly different face
///    starts everything again, so nobody can borrow someone else's match.
/// 3. The wink or blink must come from that same tracked, still-matching face.
/// 4. Only the eyes may change. If the whole face is squashed, it is a photo being tilted or folded.
///    If the closed eye is perfectly smooth, something is covering it.
public struct ScanSession {
    public enum Phase: Equatable, Sendable { case searching, recognised, unlocked }

    public struct Rules: Sendable {
        public var threshold: Float
        public var mode: LivenessMode
        public var eyes: EyeBaseline

        /// Matching frames needed before a wink counts. More are needed when there is no wink check.
        public var framesNeeded: Int { mode == .lookOnly ? 6 : 3 }
        /// Closing the eyes changes a face slightly, so those frames get this much slack.
        public var closedEyeSlack: Float = 0.06
        /// Below `threshold - strangerMargin`, a clear frame counts as a different person.
        public var strangerMargin: Float = 0.10
        public var minQuality: Float = 0.12
        public var minFaceWidth: CGFloat = 0.10
        public var maxGap: TimeInterval = 0.40
        public var minOverlap: CGFloat = 0.45
        public var winkFrames = 2
        public var winkAsymmetry: Float = 0.25
        public var maxBlink: TimeInterval = 0.60
        /// Two blinks this close together are on purpose.
        public var doubleBlink: TimeInterval = 1.2
        /// How much the shape of the face may differ from a moment ago while an eye is closed.
        public var maxShapeChange: Float = 0.15
        /// How much smaller the face may get in that time.
        public var maxShrink: CGFloat = 0.10
        /// Real eyelids measured 0.16 or more, a finger or paper about 0.02.
        public var minEyeDetail: Float = 0.10

        public init(threshold: Float, mode: LivenessMode, eyes: EyeBaseline) {
            self.threshold = threshold
            self.mode = mode
            self.eyes = eyes
        }
    }

    public private(set) var phase: Phase = .searching
    private let rules: Rules

    private var lastBox: CGRect?
    private var lastTime: TimeInterval = 0
    private var matched = 0
    private var winkCount = 0
    private var blinkStart: TimeInterval?
    private var lastBlink: TimeInterval?
    private var recentLeft: [Float] = []
    private var recentRight: [Float] = []
    private var recentShape: [Float] = []
    private var recentHeight: [Float] = []

    private var strangerFrames = 0
    private var everRecognised = false

    public init(rules: Rules) { self.rules = rules }

    /// Feeds one frame. Returns the current phase.
    @discardableResult
    public mutating func add(_ faces: [FaceSample], at time: TimeInterval) -> Phase {
        guard phase != .unlocked else { return phase }

        // Follow the face that looks most like the owner.
        let usable = faces.filter { $0.box.width >= rules.minFaceWidth && $0.similarity.isFinite }
        guard let face = usable.max(by: { $0.similarity < $1.similarity }) else {
            if time - lastTime > rules.maxGap { reset() }
            return phase
        }

        if let last = lastBox, time - lastTime > rules.maxGap || overlap(last, face.box) < rules.minOverlap {
            reset()
        }
        lastBox = face.box
        lastTime = time

        let (left, right) = openness(of: face)
        let closed = rules.eyes.closedRatio
        let open = closed + 0.15
        let bothOpen = left >= open && right >= open
        let clear = face.quality >= rules.minQuality

        if bothOpen {
            if clear, face.similarity >= rules.threshold {
                matched += 1
                remember(face)
            } else if clear, face.similarity < rules.threshold - rules.strangerMargin {
                strangerFrames += 1
                reset(keepingTrack: true)
                return phase
            }
        }

        guard matched >= rules.framesNeeded else {
            winkCount = 0
            blinkStart = nil
            return phase
        }
        everRecognised = true
        phase = .recognised

        if rules.mode == .lookOnly || (stillOwner(face) && sawWinkOrBlink(face, left, right, open: open, at: time)) {
            phase = .unlocked
        }
        return phase
    }

    /// The result to report when time runs out.
    public var outcomeAtTimeout: ScanOutcome {
        if phase == .unlocked { return .unlocked }
        if everRecognised { return .noWink }
        return strangerFrames >= 8 ? .stranger : .noFace
    }

    // MARK: - Pieces

    private func stillOwner(_ face: FaceSample) -> Bool {
        face.similarity >= rules.threshold - rules.closedEyeSlack
    }

    private mutating func sawWinkOrBlink(_ face: FaceSample, _ left: Float, _ right: Float, open: Float, at time: TimeInterval) -> Bool {
        let closed = rules.eyes.closedRatio
        guard keepsItsShape(face), left >= closed || face.leftDetail >= rules.minEyeDetail,
              right >= closed || face.rightDetail >= rules.minEyeDetail else {
            winkCount = 0
            blinkStart = nil
            return false
        }
        let low = min(left, right), high = max(left, right)

        // Wink: one eye clearly closed, the other clearly more open, for a couple of frames.
        if low < closed, high - low >= rules.winkAsymmetry {
            winkCount += 1
            if winkCount >= rules.winkFrames { return true }
        } else {
            winkCount = 0
        }

        // Blink: both eyes close, then both open again quickly.
        guard rules.mode == .winkOrBlink || rules.mode == .onPurpose else { return false }
        if left < closed, right < closed {
            if blinkStart == nil { blinkStart = time }
        } else if let start = blinkStart, left >= open, right >= open {
            blinkStart = nil
            guard time - start <= rules.maxBlink else { return false }
            if rules.mode == .winkOrBlink { return true }
            defer { lastBlink = time }
            return lastBlink.map { time - $0 <= rules.doubleBlink } ?? false
        }
        return false
    }

    private func keepsItsShape(_ face: FaceSample) -> Bool {
        let shape = median(recentShape), height = CGFloat(median(recentHeight))
        return shape > 0 && abs(face.shape / shape - 1) <= rules.maxShapeChange && face.box.height >= height * (1 - rules.maxShrink)
    }

    /// Eye openness relative to normal. "Normal" follows the light and angle of this scan, but can
    /// never drop far below what was enrolled, so half-closed eyes do not become the new normal.
    private func openness(of face: FaceSample) -> (Float, Float) {
        func relative(_ value: Float, _ recent: [Float], _ enrolled: Float) -> Float {
            guard enrolled > 0.01 else { return 0 }
            let normal = recent.count >= 3 ? min(max(median(recent), enrolled * 0.75), enrolled * 1.3) : enrolled
            return value / normal
        }
        return (relative(face.leftEye, recentLeft, rules.eyes.left),
                relative(face.rightEye, recentRight, rules.eyes.right))
    }

    private mutating func remember(_ face: FaceSample) {
        recentLeft.append(face.leftEye)
        recentRight.append(face.rightEye)
        recentShape.append(face.shape)
        recentHeight.append(Float(face.box.height))
        if recentLeft.count > 12 {
            recentLeft.removeFirst()
            recentRight.removeFirst()
            recentShape.removeFirst()
            recentHeight.removeFirst()
        }
    }

    private mutating func reset(keepingTrack: Bool = false) {
        phase = .searching
        matched = 0
        winkCount = 0
        blinkStart = nil
        lastBlink = nil
        recentLeft.removeAll()
        recentRight.removeAll()
        recentShape.removeAll()
        recentHeight.removeAll()
        if !keepingTrack { lastBox = nil }
    }

    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull else { return 0 }
        let shared = i.width * i.height
        return shared / (a.width * a.height + b.width * b.height - shared)
    }
}
