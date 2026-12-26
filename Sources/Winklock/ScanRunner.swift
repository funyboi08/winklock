import Foundation
import Security
import WinklockCore

/// Starts a scanner process and passes on what it reports. All callbacks arrive on the main queue.
final class ScanRunner {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var pending = Data()
    private var done = false
    private let onEvent: (ScanEvent) -> Void

    init?(_ request: ScanRequest, onEvent: @escaping (ScanEvent) -> Void) {
        self.onEvent = onEvent
        guard let binary = Bundle.main.executableURL, var message = try? JSONEncoder().encode(request) else { return nil }
        message.append(UInt8(ascii: "\n"))
        process.executableURL = binary
        process.arguments = ["--scan"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        // Only trust a scanner that is running exactly the same signed code as this process.
        guard CodeIdentity.isSameCode(pid: process.processIdentifier) else {
            log.error("Scanner failed the signature check")
            process.terminate()
            return nil
        }
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async { self?.receive(data) }
        }
        do { try input.fileHandleForWriting.write(contentsOf: message) } catch {
            process.terminate()
            return nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + request.timeout + 5) { [weak self] in
            self?.end(.cameraUnavailable)
        }
    }

    func cancel() {
        done = true
        stop()
    }

    private func receive(_ data: Data) {
        guard !done else { return }
        if data.isEmpty { return end(.cameraUnavailable) } // The scanner quit without a result.
        pending.append(data)
        while !done, let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
            pending.removeSubrange(pending.startIndex...newline)
            switch ScanEvent(line: line) {
            case .finished(let outcome): end(outcome)
            case let event?: onEvent(event)
            case nil: break
            }
        }
    }

    private func end(_ outcome: ScanOutcome) {
        guard !done else { return }
        done = true
        stop()
        onEvent(.finished(outcome))
    }

    private func stop() {
        output.fileHandleForReading.readabilityHandler = nil
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

enum CodeIdentity {
    /// True if `pid` runs validly signed code with the same code hash as this process.
    static func isSameCode(pid: pid_t) -> Bool {
        var own: SecCode?, other: SecCode?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own,
              SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &other) == errSecSuccess, let other,
              SecCodeCheckValidity(other, [], nil) == errSecSuccess,
              let a = hash(own), let b = hash(other) else { return false }
        return a == b
    }

    private static func hash(_ code: SecCode) -> Data? {
        var file: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &info) == errSecSuccess else { return nil }
        return (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data
    }
}
