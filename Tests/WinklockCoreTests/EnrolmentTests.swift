import Foundation
import Testing
@testable import WinklockCore

private func frame(_ print: [Float] = [1, 0], yaw: Float = 0, pitch: Float = 0, quality: Float = 0.5, width: Double = 0.25,
                   left: Float = 0.3, right: Float = 0.3) -> EnrolmentSample {
    EnrolmentSample(print: print, revision: 7, quality: quality, yaw: yaw, pitch: pitch, faceWidth: width, leftEye: left, rightEye: right)
}

@Suite struct EnrolmentRules {
    /// `sign` is the yaw sign the camera happens to use for this person's left.
    private func upToCircle(sign: Float = 1, tilt: Float = 0) -> Enrolment {
        var e = Enrolment()
        for _ in 0..<14 { e.add([frame(pitch: tilt)]) }
        for _ in 0..<7 { e.add([frame(yaw: 0.3 * sign, pitch: tilt)]) }
        for _ in 0..<7 { e.add([frame(yaw: -0.3 * sign, pitch: tilt)]) }
        return e
    }

    /// Moves the head once round, starting at the right.
    private func roll(_ e: inout Enrolment, sign: Float = 1, tilt: Float = 0, steps: Int = 40) {
        for i in 0...steps where e.step == .circle {
            let a = 2 * Double.pi * Double(i) / Double(steps)
            e.add([frame(yaw: -Float(cos(a)) * 0.26 * sign, pitch: tilt - Float(sin(a)) * 0.2)])
        }
    }

    private func upToEyes() -> Enrolment {
        var e = upToCircle()
        roll(&e)
        return e
    }

    @Test(arguments: [Float(1), -1]) func leftRightThenCircle(sign: Float) {
        var e = upToCircle(sign: sign)
        #expect(e.step == .circle)
        #expect(e.marks[54], "left middle is lit")
        #expect(e.marks[18], "right middle is lit")
        #expect(!e.marks[0] && !e.marks[36], "top and bottom are not lit yet")
        roll(&e, sign: sign)
        #expect(e.circleIsComplete)
        #expect(e.step == .eyes)
    }

    @Test func lookingUpLightsTheTopEvenWithATiltedScreen() {
        var e = upToCircle(tilt: 0.25)
        #expect(e.step == .circle)
        e.add([frame(pitch: 0.25 - 0.2)]) // Negative pitch is up.
        #expect(e.marks[0] && !e.marks[36])
        #expect(e.direction.y > 1)
    }

    @Test func smallMovementsDoNotFillTheCircle() {
        var e = upToCircle()
        let before = e.marks
        for i in 0..<200 { e.add([frame(yaw: Float(cos(Double(i))) * 0.08, pitch: Float(sin(Double(i))) * 0.06)]) }
        #expect(e.marks == before)
    }

    @Test func circleCanBeSkippedButOnlyAtTheCircle() {
        var e = Enrolment()
        e.skipCircle()
        #expect(e.step == .straight)
        e = upToCircle()
        e.skipCircle()
        #expect(e.step == .eyes && e.circleIsComplete)
    }

    @Test func learnsTheWink() throws {
        var e = upToEyes()
        #expect(e.profile == nil)
        for _ in 0..<2 {
            for _ in 0..<3 { e.add([frame(left: 0.06)]) }
            for _ in 0..<3 { e.add([frame()]) }
        }
        let p = try #require(e.profile)
        #expect(e.learnedWink)
        #expect(abs(p.eyes.closedRatio - 0.56) < 0.01)
        #expect(p.similarity(to: [1, 0], revision: 7) > 0.999)
    }

    @Test func learnsABlinkToo() throws {
        var e = upToEyes()
        for _ in 0..<2 { e.add([frame(left: 0.05, right: 0.06)]); e.add([frame()]) }
        let p = try #require(e.profile)
        #expect(!e.learnedWink)
        #expect(p.eyes.closedRatio == EyeBaseline.defaultClosedRatio, "a blink never loosens the rule")
    }

    @Test func halfABlinkDoesNotCount() {
        var e = upToEyes()
        for _ in 0..<5 { e.add([frame(left: 0.19, right: 0.19)]); e.add([frame()]) }
        #expect(e.closuresSeen == 0)
    }

    @Test func guidesOverTheTopThenTheBottom() {
        var e = upToCircle()
        #expect(e.shouldLookUp)
        for i in 0...10 { let a = Double.pi * Double(i) / 10; e.add([frame(yaw: -Float(cos(a)) * 0.26, pitch: -Float(sin(a)) * 0.2)]) }
        #expect(e.step == .circle)
        #expect(!e.shouldLookUp)
    }

    /// The circle guides and checks. What is stored comes only from straight, left and right,
    /// which is what the accuracy measurements are about.
    @Test func theCircleDoesNotChangeTheStoredFace() throws {
        var skipped = upToCircle(), rolled = upToCircle()
        skipped.skipCircle()
        for i in 0...40 where rolled.step == .circle {
            let a = 2 * Double.pi * Double(i) / 40
            rolled.add([frame([0.8, 0.6], yaw: -Float(cos(a)) * 0.26, pitch: -Float(sin(a)) * 0.2)])
        }
        skipped.skipEyes()
        rolled.skipEyes()
        let a = try #require(skipped.profile), b = try #require(rolled.profile)
        #expect(a.looks == b.looks)
    }

    @Test func eyesHeldShutAreNotABlink() {
        var e = upToEyes()
        for _ in 0..<60 { e.add([frame(left: 0.05, right: 0.05)]) }
        e.add([frame()])
        #expect(e.closuresSeen == 0)
    }

    @Test func eyesOnlyCountWhenLookingStraight() {
        var e = upToEyes()
        for _ in 0..<5 { e.add([frame(yaw: 0.4, left: 0.05, right: 0.05)]); e.add([frame(yaw: 0.4)]) }
        #expect(e.closuresSeen == 0)
        #expect(e.hint == .lookStraight)
    }

    @Test func eyesCanBeSkipped() {
        var e = upToEyes()
        e.skipEyes()
        #expect(e.profile?.eyes.closedRatio == EyeBaseline.defaultClosedRatio)
    }

    @Test func anotherPersonCannotJoinIn() {
        var e = Enrolment()
        for _ in 0..<5 { e.add([frame()]) }
        for _ in 0..<40 { e.add([frame([0, 1])]) }
        #expect(e.step == .straight)
        #expect(e.hint == .holdStill)

        e = upToCircle()
        let before = e.marks
        for i in 0..<40 { e.add([frame([0, 1], yaw: Float(cos(Double(i))) * 0.26, pitch: Float(sin(Double(i))) * 0.2)]) }
        #expect(e.marks == before)
    }

    @Test func turningTheSameWayTwiceDoesNotCount() {
        var e = Enrolment()
        for _ in 0..<14 { e.add([frame()]) }
        for _ in 0..<30 { e.add([frame(yaw: 0.3)]) }
        #expect(e.step == .right)
    }

    @Test func givesUsefulHints() {
        var e = Enrolment()
        e.add([]); #expect(e.hint == .noFace)
        e.add([frame(), frame(width: 0.2)]); #expect(e.hint == .oneFaceOnly)
        e.add([frame(width: 0.08)]); #expect(e.hint == .comeCloser)
        e.add([frame(quality: 0.05)]); #expect(e.hint == .moreLight)
        e.add([frame(yaw: 0.4)]); #expect(e.hint == .lookStraight)
        #expect(e.step == .straight)
    }
}
