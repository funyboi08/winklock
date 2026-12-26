import CoreVideo
import FaceEngine
import Foundation
import WinklockCore

extension WLFace {
    var printValues: [Float]? {
        self.print.map { data in data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
    }

    func sample(against profile: FaceProfile) -> FaceSample {
        FaceSample(box: box,
                   similarity: printValues.map { profile.similarity(to: $0, revision: printRevision) } ?? -1,
                   quality: quality, leftEye: leftEye, rightEye: rightEye,
                   shape: shape, leftDetail: leftDetail, rightDetail: rightDetail)
    }
}

/// The `--scan` role. Reads one request, looks for the owner, reports, and quits.
/// It never sees the password and has no way to unlock anything.
enum Scanner {
    private static let finishLock = NSLock()

    static func run() -> Never {
        guard let line = readLine(strippingNewline: true),
              let request = try? JSONDecoder().decode(ScanRequest.self, from: Data(line.utf8)) else { exit(2) }
        guard WLFaceEngine.isAvailable else { finish(.engineUnavailable) }

        // Load the models while the camera is still starting up.
        let engine = WLFaceEngine()
        DispatchQueue.global(qos: .userInteractive).async { WLFaceEngine().warmUp() }

        var session = ScanSession(rules: .init(threshold: request.strictness.threshold, mode: request.mode, eyes: request.profile.eyes))
        let sessionLock = NSLock()
        let camera = Camera(request.camera) { buffer, time in
            let faces = engine.faces(in: buffer).map { $0.sample(against: request.profile) }
            sessionLock.lock()
            let before = session.phase, after = session.add(faces, at: time)
            sessionLock.unlock()
            guard before != after else { return }
            switch after {
            case .unlocked: finish(.unlocked)
            case .recognised: send(.recognised)
            case .searching: send(.lost)
            }
        }
        do { try camera.start() } catch { finish(.cameraUnavailable) }

        DispatchQueue.main.asyncAfter(deadline: .now() + request.timeout) {
            sessionLock.lock()
            finish(session.outcomeAtTimeout)
        }
        // If the agent goes away, so does the scanner.
        DispatchQueue.global().async {
            while readLine() != nil {}
            exit(0)
        }
        withExtendedLifetime(camera) { dispatchMain() }
    }

    private static func send(_ event: ScanEvent) {
        FileHandle.standardOutput.write(Data((event.line + "\n").utf8))
    }

    private static func finish(_ outcome: ScanOutcome) -> Never {
        finishLock.lock() // Never released, so only one result is ever sent.
        send(.finished(outcome))
        exit(0)
    }
}
