import Foundation

/// What has to happen, besides recognising the face, before Winklock unlocks.
public enum LivenessMode: String, Codable, CaseIterable, Sendable {
    /// A deliberate wink, or the next natural blink.
    case winkOrBlink
    /// Only a wink: one eye closed while the other stays open.
    case winkOnly
    /// Recognition alone. A photo could pass, so the app warns about it.
    case lookOnly
    /// A wink, or two blinks in quick succession. Used to approve something, where one natural blink
    /// must not be enough.
    case onPurpose
}

public enum Strictness: String, Codable, CaseIterable, Sendable {
    case standard, high, maximum

    /// Cosine similarity a frame must reach. Measured with `winklock-dev bench`, see docs/ACCURACY.md.
    public var threshold: Float {
        switch self {
        case .standard: 0.88
        case .high: 0.90
        case .maximum: 0.92
        }
    }
}

/// How open the owner's eyes normally are, so the wink check adapts to each person.
public struct EyeBaseline: Codable, Equatable, Sendable {
    public var left: Float
    public var right: Float
    /// An eye counts as closed below this fraction of its normal openness.
    public var closedRatio: Float

    public static let defaultClosedRatio: Float = 0.55

    public init(left: Float, right: Float, closedRatio: Float = Self.defaultClosedRatio) {
        self.left = left
        self.right = right
        self.closedRatio = min(max(closedRatio, 0.45), 0.70)
    }
}

/// Everything the scanner needs to recognise the owner. Never contains a photo or the password.
public struct FaceProfile: Codable, Equatable, Sendable {
    public static let maxLooks = 3

    /// One averaged, unit-length descriptor per enrolled look (for example with and without glasses).
    public var looks: [[Float]]
    /// macOS model version that made them.
    public var revision: UInt64
    public var eyes: EyeBaseline

    public init(looks: [[Float]], revision: UInt64, eyes: EyeBaseline) {
        self.looks = looks
        self.revision = revision
        self.eyes = eyes
    }

    /// Best cosine similarity against any look. Returns -1, which never matches, if the descriptors
    /// are not comparable.
    public func similarity(to print: [Float], revision: UInt64) -> Float {
        guard revision == self.revision else { return -1 }
        return looks.map { cosine($0, print) }.max() ?? -1
    }
}

/// Cosine similarity of two unit vectors, or -1 if they cannot be compared.
public func cosine(_ a: [Float], _ b: [Float]) -> Float {
    guard a.count == b.count, !a.isEmpty else { return -1 }
    var sum: Float = 0
    for i in a.indices { sum += a[i] * b[i] }
    return sum.isFinite ? sum : -1
}

/// Averages several descriptors of one person into a unit vector.
public func averagePrint(_ prints: [[Float]]) -> [Float]? {
    guard let n = prints.first?.count, n > 0, prints.allSatisfy({ $0.count == n }) else { return nil }
    var sum = [Float](repeating: 0, count: n)
    for p in prints { for i in 0..<n { sum[i] += p[i] } }
    let length = sum.reduce(0) { $0 + $1 * $1 }.squareRoot()
    guard length.isFinite, length > 1e-6 else { return nil }
    return sum.map { $0 / length }
}

public func median(_ values: [Float]) -> Float {
    guard !values.isEmpty else { return 0 }
    let s = values.sorted()
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
}
