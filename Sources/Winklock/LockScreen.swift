import AppKit
import ApplicationServices

/// Facts about the lock screen, and the one place that types the password.
enum LockScreen {
    private static var sessionInfo: [String: Any] { CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:] }

    static var isLocked: Bool {
        let s = sessionInfo
        return (s["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue == true
            && (s["kCGSSessionOnConsoleKey"] as? NSNumber)?.boolValue == true
    }

    static var mayType: Bool { AXIsProcessTrusted() }

    static func askToType() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    static func secondsSinceKey() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    }

    /// The process that has claimed secure keyboard input is the lock screen's password field.
    private static var passwordFieldIsActive: Bool {
        guard let pid = (sessionInfo["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value else { return false }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.loginwindow"
    }

    /// Types the password, but only into the lock screen. Returns false if nothing was typed.
    static func enter(_ password: [UniChar], replacingStrayKeys: Bool) -> Bool {
        guard isLocked, mayType, !password.isEmpty else { return false }
        let source = CGEventSource(stateID: .hidSystemState)

        // Wake the password field with a key that types nothing, then give it a moment to appear.
        press(56, source) // Shift
        let deadline = Date().addingTimeInterval(0.5)
        while !passwordFieldIsActive, Date() < deadline { usleep(15_000) }
        log.notice("Password field active: \(passwordFieldIsActive)")

        if replacingStrayKeys { press(0, source, .maskCommand) } // Command-A

        // Last check, directly before typing. Unlocking with Touch ID in the meantime must not send
        // the password to whichever app is in front.
        for start in stride(from: 0, to: password.count, by: 20) {
            guard isLocked else { return false }
            let part = Array(password[start..<min(start + 20, password.count)])
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                event?.post(tap: .cghidEventTap)
            }
            usleep(8_000)
        }
        guard isLocked else { return false }
        press(36, source) // Return
        return true
    }

    private static func press(_ key: CGKeyCode, _ source: CGEventSource?, _ flags: CGEventFlags = []) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
