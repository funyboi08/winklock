import AppKit

/// Unlock and failure sounds, synthesised in code so the app carries no audio files.
public final class Chime {
    private struct Note { let start, frequency, length, volume: Double }
    private static let rate = 44_100.0

    private var playing: NSSound?

    public init() {}

    /// A soft latch click, then two rising bell notes.
    public func unlocked() {
        play([Note(start: 0.00, frequency: 1800, length: 0.02, volume: 0.10),
              Note(start: 0.06, frequency: 783.99, length: 0.50, volume: 0.30),
              Note(start: 0.17, frequency: 1174.66, length: 0.75, volume: 0.34)])
    }

    /// Two short low notes.
    public func failed() {
        play([Note(start: 0.00, frequency: 233.08, length: 0.14, volume: 0.34),
              Note(start: 0.13, frequency: 174.61, length: 0.22, volume: 0.34)])
    }

    private func play(_ notes: [Note]) {
        playing?.stop()
        playing = NSSound(data: Self.wav(notes))
        playing?.play()
    }

    private static func wav(_ notes: [Note]) -> Data {
        let seconds = notes.map { $0.start + $0.length }.max() ?? 0
        var mix = [Double](repeating: 0, count: Int(seconds * rate))
        for note in notes {
            let first = Int(note.start * rate), count = Int(note.length * rate)
            for i in 0..<count where first + i < mix.count {
                let t = Double(i) / rate, phase = 2 * .pi * note.frequency * t
                let attack = min(t / 0.004, 1), release = min(Double(count - i) / (0.02 * rate), 1)
                // A bell-like tone: the overtones fade faster than the main note.
                let tone = sin(phase) * exp(-5.5 * t / note.length)
                    + 0.35 * sin(2 * phase) * exp(-9 * t / note.length)
                    + 0.12 * sin(3.01 * phase) * exp(-14 * t / note.length)
                mix[first + i] += tone * attack * release * note.volume
            }
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(mix.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for s in mix { put(Int16(max(-1, min(1, s)) * 32_000)) }
        return data
    }
}
