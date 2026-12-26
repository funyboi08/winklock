import CoreGraphics
import Foundation
import Testing
@testable import WinklockCore

private let eyes = EyeBaseline(left: 0.30, right: 0.30)
private let home = CGRect(x: 0.35, y: 0.3, width: 0.25, height: 0.35)

/// Plays frames at 20 per second.
private struct Player {
    var session: ScanSession
    var time: TimeInterval = 100

    init(_ mode: LivenessMode = .winkOrBlink) {
        session = ScanSession(rules: .init(threshold: Strictness.high.threshold, mode: mode, eyes: eyes))
    }

    @discardableResult
    mutating func play(_ n: Int, sim: Float = 0.95, left: Float = 0.30, right: Float = 0.30,
                       box: CGRect = home, quality: Float = 0.4, shape: Float = 1, detail: Float = 0.5) -> ScanSession.Phase {
        for _ in 0..<n {
            time += 0.05
            session.add([FaceSample(box: box, similarity: sim, quality: quality, leftEye: left, rightEye: right,
                                    shape: shape, leftDetail: detail, rightDetail: detail)], at: time)
        }
        return session.phase
    }

    @discardableResult
    mutating func empty(_ n: Int) -> ScanSession.Phase {
        for _ in 0..<n { time += 0.05; session.add([], at: time) }
        return session.phase
    }
}

/// Values are what the real engine reported for photos that were tilted, folded or covered.
@Suite struct PhotoTricks {
    private func small(_ scale: CGFloat) -> CGRect {
        home.insetBy(dx: home.width * (1 - scale) / 2, dy: home.height * (1 - scale) / 2)
    }

    @Test func tiltingAPhotoIsNotABlink() {
        var p = Player()
        p.play(6)
        for _ in 0..<5 {
            p.play(3, left: 0.12, right: 0.12, box: small(0.62), shape: 0.53)
            #expect(p.play(6) == .recognised)
        }
    }

    @Test func tiltingAPhotoWhileMovingItCloserIsNotABlink() {
        var p = Player()
        p.play(6)
        p.play(3, left: 0.12, right: 0.12, shape: 0.6)
        #expect(p.play(6) == .recognised)
    }

    @Test func foldingAPhotoIsNotABlink() {
        var p = Player()
        p.play(6)
        p.play(3, left: 0.12, right: 0.12, box: small(0.79), shape: 0.87)
        #expect(p.play(6) == .recognised)
    }

    @Test func coveringTheEyesIsNotABlinkOrWink() {
        var p = Player()
        p.play(6)
        p.play(3, left: 0.08, right: 0.08, detail: 0.02)
        #expect(p.play(6) == .recognised)
        #expect(p.play(4, left: 0.08, detail: 0.02) == .recognised)
    }

    @Test func unknownShapeNeverUnlocks() {
        var p = Player()
        p.play(6, shape: 0)
        p.play(3, left: 0.08, right: 0.08, shape: 0)
        #expect(p.play(3, shape: 0) == .recognised)
    }

    @Test func realBlinkWithASmallNodStillUnlocks() {
        var p = Player()
        p.play(6)
        p.play(3, left: 0.08, right: 0.08, box: small(0.95), shape: 0.92, detail: 0.17)
        #expect(p.play(1, box: small(0.95), shape: 0.93) == .unlocked)
    }

    @Test func aRejectedTrickDoesNotBlockTheOwner() {
        var p = Player()
        p.play(6)
        p.play(3, left: 0.12, right: 0.12, shape: 0.5)
        p.play(4)
        p.play(3, left: 0.08, right: 0.08)
        #expect(p.play(1) == .unlocked)
    }

    @Test func levelsGetStricter() {
        #expect(Strictness.standard.threshold < Strictness.high.threshold)
        #expect(Strictness.high.threshold < Strictness.maximum.threshold)
        #expect(Strictness.standard.threshold >= 0.88)
    }
}

@Suite struct ApprovingOnPurpose {
    @Test func oneNaturalBlinkIsNotEnough() {
        var p = Player(.onPurpose)
        p.play(6)
        p.play(3, left: 0.08, right: 0.08)
        #expect(p.play(40) == .recognised)
        // Another one, two seconds later, is still natural.
        p.play(3, left: 0.08, right: 0.08)
        #expect(p.play(6) == .recognised)
    }

    @Test func twoQuickBlinksApprove() {
        var p = Player(.onPurpose)
        p.play(6)
        p.play(3, left: 0.08, right: 0.08)
        p.play(4)
        p.play(3, left: 0.08, right: 0.08)
        #expect(p.play(1) == .unlocked)
    }

    @Test func aWinkApproves() {
        var p = Player(.onPurpose)
        p.play(6)
        #expect(p.play(2, left: 0.08) == .unlocked)
    }

    @Test func blinksOfTwoPeopleDoNotAddUp() {
        var p = Player(.onPurpose)
        p.play(6)
        p.play(3, left: 0.08, right: 0.08)
        p.play(1)
        p.play(2, sim: 0.4)
        p.play(5)
        p.play(3, left: 0.08, right: 0.08)
        #expect(p.play(2) == .recognised)
    }

    @Test func tiltedPhotoNeverApproves() {
        var p = Player(.onPurpose)
        p.play(6)
        for _ in 0..<6 {
            p.play(3, left: 0.12, right: 0.12, shape: 0.55)
            #expect(p.play(4) == .recognised)
        }
    }
}

@Suite struct UnlockRules {
    @Test func ownerWithWinkUnlocks() {
        var p = Player()
        #expect(p.play(5) == .recognised)
        #expect(p.play(2, sim: 0.90, left: 0.08) == .unlocked)
    }

    @Test func eitherEyeWorks() {
        var p = Player(.winkOnly)
        p.play(5)
        #expect(p.play(2, right: 0.08) == .unlocked)
    }

    @Test func squintingOtherEyeStillCountsAsWink() {
        var p = Player(.winkOnly)
        p.play(5)
        #expect(p.play(2, left: 0.06, right: 0.19) == .unlocked)
    }

    @Test func ownerWithBlinkUnlocks() {
        var p = Player()
        p.play(5)
        #expect(p.play(3, left: 0.08, right: 0.08) == .recognised)
        #expect(p.play(1) == .unlocked)
    }

    @Test func blinkDoesNotCountInWinkOnlyMode() {
        var p = Player(.winkOnly)
        p.play(5); p.play(3, left: 0.08, right: 0.08)
        #expect(p.play(5) == .recognised)
    }

    @Test func stillPhotoNeverUnlocks() {
        var p = Player()
        #expect(p.play(400) == .recognised)
        #expect(p.session.outcomeAtTimeout == .noWink)
    }

    @Test func photoOfSomeoneWinkingNeverUnlocks() {
        var p = Player()
        #expect(p.play(400, left: 0.05) == .searching)
    }

    @Test func photoWithClosedEyesNeverUnlocks() {
        var p = Player()
        #expect(p.play(400, left: 0.05, right: 0.05) == .searching)
    }

    @Test func strangerNeverUnlocks() {
        var p = Player()
        for _ in 0..<40 { p.play(6, sim: 0.6); p.play(3, sim: 0.6, left: 0.05); p.play(3, sim: 0.6, left: 0.05, right: 0.05) }
        #expect(p.session.phase == .searching)
        #expect(p.session.outcomeAtTimeout == .stranger)
    }

    @Test func lookalikeJustUnderThresholdNeverUnlocks() {
        var p = Player()
        for _ in 0..<40 { p.play(6, sim: 0.879); p.play(3, sim: 0.879, left: 0.05) }
        #expect(p.session.phase == .searching)
    }

    @Test func strangerCannotWinkAfterOwnerMatched() {
        var p = Player()
        p.play(5)
        #expect(p.play(4, sim: 0.6, left: 0.05) != .unlocked)
    }

    @Test func differentFaceResetsProgress() {
        var p = Player()
        p.play(5)
        #expect(p.play(1, sim: 0.6) == .searching)
        #expect(p.play(2, left: 0.05) == .searching)
    }

    @Test func jumpToAnotherPlaceResetsProgress() {
        var p = Player()
        p.play(5)
        #expect(p.play(2, left: 0.05, box: CGRect(x: 0.0, y: 0.1, width: 0.25, height: 0.35)) == .searching)
    }

    @Test func leavingTheFrameResetsProgress() {
        var p = Player()
        p.play(5)
        #expect(p.empty(12) == .searching)
        #expect(p.play(2, left: 0.05) == .searching)
    }

    @Test func oneDroppedFrameIsFine() {
        var p = Player()
        p.play(5); p.empty(2)
        #expect(p.play(2, left: 0.05) == .unlocked)
    }

    @Test func eyesHeldShutAreNotABlink() {
        var p = Player()
        p.play(5); p.play(30, left: 0.05, right: 0.05)
        #expect(p.play(1) == .recognised)
    }

    @Test func singleNoisyFrameIsNotAWink() {
        var p = Player()
        p.play(5); p.play(1, left: 0.05)
        #expect(p.play(3) == .recognised)
    }

    @Test func blurryFramesDoNotCount() {
        var p = Player()
        #expect(p.play(50, quality: 0.05) == .searching)
    }

    @Test func farAwayFaceIsIgnored() {
        var p = Player()
        #expect(p.play(50, box: CGRect(x: 0.5, y: 0.5, width: 0.05, height: 0.07)) == .searching)
        #expect(p.session.outcomeAtTimeout == .noFace)
    }

    @Test func lookOnlyNeedsMoreFrames() {
        var p = Player(.lookOnly)
        #expect(p.play(5) == .searching)
        #expect(p.play(1) == .unlocked)
    }

    @Test func badNumbersNeverMatch() {
        var p = Player()
        #expect(p.play(50, sim: .nan) == .searching)
    }

    @Test func ownerIsFoundNextToAStranger() {
        var s = ScanSession(rules: .init(threshold: 0.88, mode: .winkOrBlink, eyes: eyes))
        let other = CGRect(x: 0.0, y: 0.2, width: 0.3, height: 0.4)
        for i in 0..<5 {
            s.add([FaceSample(box: other, similarity: 0.55, quality: 0.5, leftEye: 0.05, rightEye: 0.3),
                   FaceSample(box: home, similarity: 0.95, quality: 0.5, leftEye: 0.3, rightEye: 0.3)], at: Double(i) * 0.05)
        }
        #expect(s.phase == .recognised, "the stranger's wink must not count")
    }
}

@Suite struct Profiles {
    @Test func modelChangeNeverMatches() {
        let p = FaceProfile(looks: [[1, 0]], revision: 7, eyes: eyes)
        #expect(p.similarity(to: [1, 0], revision: 7) == 1)
        #expect(p.similarity(to: [1, 0], revision: 8) == -1)
        #expect(p.similarity(to: [1, 0, 0], revision: 7) == -1)
        #expect(FaceProfile(looks: [], revision: 7, eyes: eyes).similarity(to: [1, 0], revision: 7) == -1)
    }

    @Test func averageIsUnitLength() throws {
        let a = try #require(averagePrint([[1, 0], [0, 1]]))
        #expect(abs(cosine(a, a) - 1) < 1e-5)
        #expect(averagePrint([]) == nil)
        #expect(averagePrint([[1, 0], [1]]) == nil)
        #expect(averagePrint([[1, 0], [-1, 0]]) == nil)
    }

    @Test func closedRatioIsClamped() {
        #expect(EyeBaseline(left: 0.3, right: 0.3, closedRatio: 0.99).closedRatio == 0.70)
        #expect(EyeBaseline(left: 0.3, right: 0.3, closedRatio: 0.01).closedRatio == 0.45)
    }
}

@Suite struct Attempts {
    @Test func fiveStrangersBlock() {
        var g = AttemptGuard()
        for _ in 0..<4 { g.record(.stranger) }
        #expect(!g.isBlocked)
        g.record(.noFace); g.record(.noWink)
        #expect(!g.isBlocked)
        g.record(.stranger)
        #expect(g.isBlocked)
        g.recordUnlock()
        #expect(!g.isBlocked)
    }

    @Test func oneRejectedPasswordBlocks() {
        var g = AttemptGuard()
        g.recordRejectedPassword()
        #expect(g.isBlocked)
    }
}

@Suite struct Messages {
    @Test func eventsSurviveTheTrip() {
        for e: ScanEvent in [.recognised, .lost, .finished(.unlocked), .finished(.stranger)] {
            #expect(ScanEvent(line: e.line) == e)
        }
        for bad in ["", "finished", "finished maybe", "recognised now", "unlocked"] {
            #expect(ScanEvent(line: bad) == nil)
        }
    }
}
