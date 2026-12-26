import Foundation

/// Sent once from the agent to the scanner, over its standard input.
public struct ScanRequest: Codable, Sendable {
    public var profile: FaceProfile
    public var mode: LivenessMode
    public var strictness: Strictness
    public var timeout: TimeInterval
    /// The external camera that was picked, or nil for the MacBook's own.
    public var camera: Hardware?

    public init(profile: FaceProfile, mode: LivenessMode, strictness: Strictness, timeout: TimeInterval, camera: Hardware? = nil) {
        self.profile = profile
        self.mode = mode
        self.strictness = strictness
        self.timeout = timeout
        self.camera = camera
    }
}

/// Sent from the scanner to the agent, one per line.
public enum ScanEvent: Equatable, Sendable {
    case recognised
    case lost
    case finished(ScanOutcome)

    public var line: String {
        switch self {
        case .recognised: return "recognised"
        case .lost: return "lost"
        case .finished(let outcome): return "finished \(outcome.rawValue)"
        }
    }

    public init?(line: String) {
        let words = line.split(separator: " ")
        switch (words.first, words.count) {
        case ("recognised", 1): self = .recognised
        case ("lost", 1): self = .lost
        case ("finished", 2):
            guard let outcome = ScanOutcome(rawValue: String(words[1])) else { return nil }
            self = .finished(outcome)
        default: return nil
        }
    }
}
