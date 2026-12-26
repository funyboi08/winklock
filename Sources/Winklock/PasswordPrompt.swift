import AppKit
import Security
import WinklockCore

/// A place where macOS asks for the Mac password now: one of its two pop-ups, or the window of an app of Apple.
struct PasswordPrompt: Equatable {
    /// The programs of Apple that ask. Anything else is ignored, however real it looks. No browsers here, because
    /// a website could copy the question and collect the password.
    private static let programs: [String: PromptFacts.Kind] = [
        "com.apple.LocalAuthentication.UIAgent": .fingerprint,
        "com.apple.SecurityAgent": .administrator,
        "com.apple.Passwords": .lockedApp,
        "com.apple.Passwords.MenuBarExtra": .lockedApp,
        "com.apple.systempreferences": .lockedApp,
        "com.apple.Notes": .lockedApp,
    ]

    let pid: pid_t
    let bundleID: String
    var kind: PromptFacts.Kind { Self.programs[bundleID]! }
    /// The question comes in a sheet, never between the normal contents.
    var asksInSheets: Bool { bundleID == "com.apple.systempreferences" }

    init?(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, Self.programs[id] != nil else { return nil }
        pid = app.processIdentifier
        bundleID = id
    }

    /// Checks Apple's signature on the running program. A name can be copied, a signature cannot.
    var isGenuine: Bool { Self.check(pid, "anchor apple and identifier \"\(bundleID)\"") }

    /// Apple sometimes lets a helper program of its own draw a part of a window.
    static func isFromApple(_ pid: pid_t) -> Bool { check(pid, "anchor apple") }

    private static func check(_ pid: pid_t, _ requirement: String) -> Bool {
        var code: SecCode?, rule: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecCodeCheckValidity(code, [], rule) == errSecSuccess
    }

    var windows: Set<Int> { Self.windows(of: pid) }

    static func windows(of pid: pid_t) -> Set<Int> {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return Set(all.compactMap { w in
            guard (w[kCGWindowOwnerPID] as? NSNumber)?.int32Value == pid, (w[kCGWindowAlpha] as? NSNumber)?.doubleValue != 0 else { return nil }
            return (w[kCGWindowNumber] as? NSNumber)?.intValue
        })
    }

    /// The pop-ups of macOS that are open now.
    static var openPopUps: [PasswordPrompt] {
        programs.filter { $0.value != .lockedApp }.keys
            .flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .compactMap(PasswordPrompt.init).filter { !$0.windows.isEmpty && $0.isGenuine }
    }
}

/// Says when a password question opens and closes. It costs nothing in between, because macOS announces
/// every program that comes to the front.
final class PasswordPromptWatcher {
    /// Whether the person wants help with these questions at all.
    var isOn: () -> Bool = { false }
    /// Why Winklock should not help now, or nil if it should.
    var whyNot: () -> String? = { "not ready" }
    var onOpen: (PasswordPrompt) -> Void = { _ in }
    var onClose: () -> Void = {}

    private(set) var current: PasswordPrompt?
    private var windows: Set<Int> = []
    private var answered = false
    private var timer: Timer?

    /// A pop-up that is open, but takes only a finger for now.
    private var considered: PasswordPrompt?

    /// An app that asks in its own window, while it is in front.
    private var lockable: PasswordPrompt?
    private var lockTimer: Timer?
    private var isChecking = false
    private var checks = 0
    private var unlockedInARow = 0

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(cameToFront), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        if let app = NSWorkspace.shared.frontmostApplication { arrived(app) }
    }

    /// The password was filled in. If the program now shows another window, that is a new question.
    func markAnswered() { answered = true }

    func stop() {
        guard current != nil else { return }
        timer?.invalidate()
        timer = nil
        current = nil
        onClose()
    }

    @objc private func cameToFront(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        arrived(app)
    }

    private func arrived(_ app: NSRunningApplication) {
        guard app.processIdentifier != getpid() else { return }
        let prompt = PasswordPrompt(app)
        // A pop-up can belong to the locked app, so only another normal app ends its turn.
        if lockable != nil, prompt?.kind == nil || prompt?.kind == .lockedApp, prompt != lockable { leaveLockable() }
        guard let prompt, current == nil, isOn() else { return }
        if let reason = whyNot() { log.notice("Not helping with \(prompt.bundleID, privacy: .public): \(reason, privacy: .public)") }
        if prompt.kind == .lockedApp { watchLockable(prompt) } else if whyNot() == nil { waitForWindow(prompt, triesLeft: 12) }
    }

    // MARK: - Pop-ups

    private func waitForWindow(_ prompt: PasswordPrompt, triesLeft: Int) {
        guard current == nil else { return }
        let found = prompt.windows
        if found.isEmpty {
            guard triesLeft > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.waitForWindow(prompt, triesLeft: triesLeft - 1) }
            return
        }
        guard prompt.isGenuine else { return log.error("Ignored a password pop-up that is not from Apple") }
        guard considered != prompt else { return }
        considered = prompt
        consider(prompt, tries: 0)
    }

    /// Starts only if the Mac password can answer the pop-up. Otherwise the camera stays off, and it looks again,
    /// because the pop-up may offer the password later.
    private func consider(_ prompt: PasswordPrompt, tries: Int) {
        PromptFiller.whyNotAnswer(prompt, describe: tries == 5) { [weak self] reason in
            guard let self, self.considered == prompt else { return }
            let now = prompt.windows
            guard !now.isEmpty, self.current == nil, self.whyNot() == nil else { return self.considered = nil }
            if let reason {
                if tries == 5 { log.notice("Not for a face: \(prompt.bundleID, privacy: .public), \(reason, privacy: .public)") }
                DispatchQueue.main.asyncAfter(deadline: .now() + (tries < 6 ? 0.08 : 0.4)) { [weak self] in self?.consider(prompt, tries: tries + 1) }
            } else {
                self.considered = nil
                self.open(prompt, now)
            }
        }
    }

    private func open(_ prompt: PasswordPrompt, _ found: Set<Int>) {
        current = prompt
        windows = found
        answered = false
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.look() }
        onOpen(prompt)
    }

    private func look() {
        guard let prompt = current else { return }
        let now = prompt.windows
        if now.isEmpty { return stop() }
        if answered, now.isDisjoint(with: windows) {
            stop()
            if whyNot() == nil, prompt.isGenuine { open(prompt, now) }
        } else {
            windows.formUnion(now)
        }
    }

    // MARK: - Apps that ask in their own window

    /// Their window stays, so its contents tell. Only while the app is in front.
    private func watchLockable(_ prompt: PasswordPrompt) {
        guard lockable != prompt, prompt.isGenuine else { return }
        lockable = prompt
        checks = 0
        lockTimer?.invalidate()
        lockTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.checkLock() }
        checkLock()
    }

    private func leaveLockable() {
        lockTimer?.invalidate()
        lockTimer = nil
        if current == lockable { stop() }
        lockable = nil
    }

    private func checkLock() {
        checks += 1
        // Often while it opens or is locked, then less often.
        guard let prompt = lockable, !isChecking, current != nil || checks < 12 || checks % (prompt.asksInSheets ? 2 : 3) == 0 else { return }
        guard current == prompt || current == nil, considered == nil else { return }
        isChecking = true
        PromptFiller.whyNotAnswer(prompt, describe: false) { [weak self] reason in
            guard let self else { return }
            let locked = reason == nil
            self.isChecking = false
            guard self.lockable == prompt else { return }
            self.unlockedInARow = locked ? 0 : self.unlockedInARow + 1
            if locked, self.current == nil, self.whyNot() == nil {
                self.current = prompt
                self.onOpen(prompt)
            } else if self.unlockedInARow >= 2, self.current == prompt {
                // Twice, because the screen is empty for a moment while it changes.
                self.checks = 12
                self.stop()
            }
        }
    }
}
