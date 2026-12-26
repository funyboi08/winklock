/// Turns face unlock off after too many failures, until the Mac is unlocked another way.
public struct AttemptGuard: Equatable, Sendable {
    public static let maxFailedScans = 5

    public private(set) var failedScans = 0
    public private(set) var passwordRejected = false

    public init() {}

    public var isBlocked: Bool { passwordRejected || failedScans >= Self.maxFailedScans }

    /// Only a visible stranger counts. An empty chair or a missing wink does not.
    public mutating func record(_ outcome: ScanOutcome) {
        if outcome == .stranger { failedScans += 1 }
    }

    /// macOS did not accept the stored password. Trying again could lock the account, so stop at once.
    public mutating func recordRejectedPassword() { passwordRejected = true }

    public mutating func recordUnlock() { self = AttemptGuard() }
}
