import AppKit
import AVFoundation
import os
import WinklockArt
import WinklockCore

let log = Logger(subsystem: "io.github.winklock", category: "app")

/// The always-running role: a menu bar item that puts the face icon on the lock screen.
final class Agent: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let scanTime: TimeInterval = 8
    /// Webcams on a cable take longer to start.
    private static let externalScanTime: TimeInterval = 11

    private var statusItem: NSStatusItem!
    private let overlay = Overlay()
    private let chime = Chime()

    private var scan: ScanRunner?
    private var settings: Process?
    private var attempts = AttemptGuard()
    private var paused = false
    private var lockedAt = Date.distantPast
    private var locked = false
    private var screenSaverIsOn = false
    /// The password box is on the screen. With a screen saver it comes only when someone is back, on top of the saver.
    private var lockScreenIsShown = false
    private var waitingForUnlock: DispatchWorkItem?
    private let prompts = PasswordPromptWatcher()
    /// Counted apart from the lock screen, so a pop-up can never turn off unlocking the Mac.
    private var promptAttempts = AttemptGuard()
    private var promptIsFilling = false
    private var waitingForPrompt: DispatchWorkItem?

    static func run() -> Never {
        let app = NSApplication.shared, agent = Agent()
        app.delegate = agent
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(agent) { app.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Vault.neverPrompt()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self
        refreshIcon()

        let workspace = NSWorkspace.shared.notificationCenter
        for (name, action) in [("screenIsLocked", #selector(screenLocked)), ("screenIsUnlocked", #selector(screenUnlocked)),
                               ("screenLockUIIsShown", #selector(lockScreenShown)), ("screenLockUIIsHidden", #selector(lockScreenHidden)),
                               ("screensaver.didstart", #selector(screenSaverStarted)), ("screensaver.didstop", #selector(screenSaverStopped))] {
            DistributedNotificationCenter.default().addObserver(self, selector: action, name: .init("com.apple." + name), object: nil,
                                                                suspensionBehavior: .deliverImmediately)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)

        overlay.onTap = { [weak self] in self?.iconTapped() }
        prompts.isOn = { (try? Vault.loadConfiguration())?.forApps == true }
        prompts.whyNot = { [weak self] in self.map { $0.whyNotHelp } ?? "not ready" }
        prompts.onOpen = { [weak self] in self?.promptOpened($0) }
        prompts.onClose = { [weak self] in self?.promptClosed() }
        prompts.start()
        if LockScreen.isLocked { screenLocked() } else if problem != nil { openSettings() }
    }

    /// Opening the app again from Finder or Spotlight shows the settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        scan?.cancel()
        settings?.terminate()
    }

    // MARK: - Lock and wake

    @objc private func screenLocked() {
        prompts.stop()
        lockedAt = Date()
        locked = true
        offerFaceUnlock()
    }

    @objc private func screenUnlocked() {
        locked = false
        lockScreenIsShown = false
        overlay.withdraw()
        waitingForUnlock?.cancel()
        waitingForUnlock = nil
        cancelScan()
        if attempts.isBlocked { log.notice("Unlocked another way, face unlock is on again") }
        attempts.recordUnlock()
        promptAttempts.recordUnlock()
        refreshIcon()
    }

    @objc private func displayWoke() { offerFaceUnlock() }
    @objc private func displaySlept() { cancelScan() }
    @objc private func screensChanged() {
        offerFaceUnlock()
        if prompts.current != nil, scan == nil, !promptIsFilling { overlay.offer() }
    }

    @objc private func screenSaverStarted() {
        screenSaverIsOn = true
        lockScreenIsShown = false
        overlay.withdraw()
    }

    /// The screen saver counts as running until the Mac is unlocked, so this is the sign that someone came back.
    @objc private func lockScreenShown() {
        lockScreenIsShown = true
        if screenSaverIsOn { log.notice("Back from the screen saver") }
        offerFaceUnlock()
    }

    /// Nobody unlocked, so the screen saver covers everything again.
    @objc private func lockScreenHidden() {
        lockScreenIsShown = false
        if screenSaverIsOn { overlay.withdraw() }
    }

    @objc private func screenSaverStopped() {
        screenSaverIsOn = false
        // Usually the Mac was just unlocked and says so in a moment. Then the icon must not flash up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.offerFaceUnlock() }
    }

    /// Puts the face icon on the lock screen. The camera stays off until the icon is tapped.
    private func offerFaceUnlock() {
        // Again a little later, because the lock screen may still be arriving.
        for delay in [0.0, 0.6, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.locked, !self.screenSaverIsOn || self.lockScreenIsShown, !self.paused, self.scan == nil, self.waitingForUnlock == nil,
                      self.problem != .notSetUp else { return }
                if let configuration = try? Vault.loadConfiguration() { self.prepareOverlay(configuration) }
                let shown = self.overlay.offer()
                if delay == 0 { log.notice("\(shown ? "Face icon shown on the lock screen" : "No face icon: the lid is closed", privacy: .public)") }
            }
        }
    }

    // MARK: - Unlocking

    private func iconTapped() {
        if prompts.current != nil { return scanForPrompt() }
        guard scan == nil, waitingForUnlock == nil, LockScreen.isLocked, overlay.displayIsAwake else { return }
        log.notice("Face icon tapped")
        if attempts.isBlocked { return refuse("Use your password") }
        if let problem { return refuse(problem.onLockScreen) }
        let started = start(sound: true) { [weak self] outcome in
            guard let self else { return }
            self.attempts.record(outcome)
            if outcome == .unlocked { self.typePassword(triesLeft: 8) }
            self.refreshIcon()
        }
        if !started { refuse("Face unlock did not start") }
    }

    /// Never fail without saying why.
    private func refuse(_ reason: String) {
        log.error("Face unlock refused: \(reason, privacy: .public)")
        overlay.restsAsIcon = locked || prompts.current != nil
        overlay.show(.failed(reason))
        refreshIcon()
    }

    private func prepareOverlay(_ configuration: Configuration) {
        overlay.animates = configuration.animation ?? true
        overlay.display = configuration.display
        overlay.cameraIsExternal = configuration.camera != nil
    }

    private func start(sound: Bool, toApprove: Bool = false, finished: @escaping (ScanOutcome) -> Void) -> Bool {
        guard let configuration = try? Vault.loadConfiguration(), let profile = configuration.profile else { return false }
        // Everybody blinks without thinking about it. That must not approve what an app wants to do.
        let mode: LivenessMode = !toApprove ? configuration.mode : configuration.mode == .winkOnly ? .winkOnly : .onPurpose
        overlay.hint = !toApprove ? "Wink to unlock" : mode == .winkOnly ? "Wink to approve" : "Wink or blink twice"
        let request = ScanRequest(profile: profile, mode: mode, strictness: configuration.strictness,
                                  timeout: configuration.camera == nil ? Self.scanTime : Self.externalScanTime, camera: configuration.camera)
        let playSound = sound && configuration.sound
        prepareOverlay(configuration)
        overlay.show(.looking)
        scan = ScanRunner(request) { [weak self] event in
            guard let self else { return }
            switch event {
            case .recognised: if mode != .lookOnly { self.overlay.show(.recognised) }
            case .lost: self.overlay.show(.looking)
            case .finished(let outcome):
                self.scan = nil
                self.present(outcome, sound: playSound)
                finished(outcome)
            }
        }
        if scan == nil { overlay.hide() }
        return scan != nil
    }

    private func present(_ outcome: ScanOutcome, sound: Bool) {
        log.notice("Scan finished: \(outcome.rawValue, privacy: .public)")
        switch outcome {
        case .unlocked:
            overlay.restsAsIcon = false
            overlay.show(.unlocked)
            if sound { chime.unlocked() }
        case .stranger:
            overlay.show(.failed("Not recognised"))
            if sound { chime.failed() }
        case .noWink: overlay.show(.failed("No wink seen"))
        case .cameraUnavailable: overlay.show(.failed("Camera not available"))
        case .engineUnavailable: overlay.show(.failed("Not supported on this macOS"))
        case .noFace: overlay.show(.failed("No face seen"))
        }
    }

    private func typePassword(triesLeft: Int) {
        guard LockScreen.isLocked else { return }
        // Someone is typing right now. Wait for a pause instead of mixing into their password.
        if LockScreen.secondsSinceKey() < 0.8 {
            guard triesLeft > 0 else { return refuse("Use your password") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.typePassword(triesLeft: triesLeft - 1) }
            return
        }
        let strayKeys = LockScreen.secondsSinceKey() < Date().timeIntervalSince(lockedAt)
        guard (try? Vault.withPassword { LockScreen.enter($0, replacingStrayKeys: strayKeys) }) == true else {
            if LockScreen.isLocked { refuse("Use your password") }
            return
        }
        let check = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.waitingForUnlock = nil
            guard LockScreen.isLocked else { return }
            log.error("The Mac did not unlock after the password was entered")
            self.attempts.recordRejectedPassword()
            self.refuse("Use your password")
        }
        waitingForUnlock = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: check)
    }

    private func cancelScan() {
        guard let scan else { return }
        scan.cancel()
        self.scan = nil
        overlay.hide()
    }

    // MARK: - Password pop-ups of apps

    /// Nil when Winklock should answer password questions of apps now.
    private var whyNotHelp: String? {
        if locked || LockScreen.isLocked { return "the screen is locked" }
        if paused { return "paused" }
        if scan != nil { return "already scanning" }
        guard let configuration = try? Vault.loadConfiguration() else { return "needs a new setup" }
        guard configuration.forApps == true else { return "turned off in the settings" }
        if let problem { return problem.rawValue }
        return ownSettingsAreWaiting ? "Winklock's own settings" : nil
    }

    /// Winklock's settings can replace the saved face, so they only open with Touch ID or the typed password.
    private var ownSettingsAreWaiting: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains { $0.processIdentifier != getpid() && PasswordPrompt.windows(of: $0.processIdentifier).isEmpty }
    }

    private func promptOpened(_ prompt: PasswordPrompt) {
        log.notice("Password pop-up opened: \(prompt.bundleID, privacy: .public)")
        promptIsFilling = false
        if let configuration = try? Vault.loadConfiguration() { prepareOverlay(configuration) }
        // The icon stays for as long as the pop-up does.
        overlay.restsAsIcon = true
        if promptAttempts.isBlocked { _ = overlay.offer() } else { scanForPrompt() }
    }

    private func promptClosed() {
        log.notice("Password pop-up closed")
        waitingForPrompt?.cancel()
        waitingForPrompt = nil
        promptIsFilling = false
        cancelScan()
        overlay.withdraw()
    }

    private func scanForPrompt() {
        guard scan == nil, !promptIsFilling, let prompt = prompts.current, !LockScreen.isLocked, overlay.displayIsAwake else { return }
        if promptAttempts.isBlocked { return refuse("Use your password") }
        if let problem { return refuse(problem.onLockScreen) }
        let started = start(sound: true, toApprove: true) { [weak self] outcome in
            guard let self, self.prompts.current == prompt else { return }
            self.promptAttempts.record(outcome)
            if outcome == .unlocked { self.answer(prompt) }
        }
        if !started { refuse("Face unlock did not start") }
    }

    private func answer(_ prompt: PasswordPrompt) {
        promptIsFilling = true
        PromptFiller.fill(prompt) { [weak self] result in
            guard let self else { return }
            log.notice("Password pop-up: \(String(describing: result), privacy: .public)")
            switch result {
            case .filled(confirmed: true):
                self.promptAttempts.recordUnlock()
                self.prompts.markAnswered()
                guard self.prompts.current == prompt else { return }
                let check = DispatchWorkItem { [weak self] in self?.promptNotAccepted() }
                self.waitingForPrompt = check
                DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: check)
            case .filled(confirmed: false):
                self.prompts.markAnswered() // The person now chooses Allow or Always Allow.
            case .leftAlone, .failed:
                self.promptIsFilling = false
                if self.prompts.current == prompt { self.refuse("Use your password") }
            }
        }
    }

    /// The pop-up closes when macOS accepts the password. If it is still there, never try that password again.
    private func promptNotAccepted() {
        waitingForPrompt = nil
        log.error("The pop-up is still open after the password was entered")
        promptIsFilling = false
        promptAttempts.recordRejectedPassword()
        refuse("Use your password")
    }

    // MARK: - Menu

    /// What stops face unlock from working, in plain words.
    private enum Problem: String {
        case notSetUp = "Set up needed"
        case otherBuild = "Set up again (Winklock was updated)"
        case camera = "Camera access needed"
        case typing = "Accessibility access needed"

        var onLockScreen: String { self == .otherBuild ? "Set up Winklock again" : rawValue }
    }

    /// Nil when everything is ready.
    private var problem: Problem? {
        do {
            guard try Vault.loadConfiguration().profile != nil else { return .notSetUp }
        } catch { return .otherBuild }
        if !Vault.hasPassword { return .notSetUp }
        if AVCaptureDevice.authorizationStatus(for: .video) != .authorized { return .camera }
        if !LockScreen.mayType { return .typing }
        return nil
    }

    private var cameraIsCovered: Bool { !Displays.lidIsOpen && (try? Vault.loadConfiguration())?.camera == nil }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let problem = self.problem
        let status = problem?.rawValue ?? (paused ? "Face unlock is paused" : cameraIsCovered ? "Lid closed: pick a webcam in Settings" : "Face unlock is on")
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        if problem == nil {
            add(menu, paused ? "Resume Face Unlock" : "Pause Face Unlock", #selector(togglePause))
            add(menu, "Try It", #selector(tryIt))
        }
        add(menu, problem == nil ? "Settings…" : "Finish Setup…", #selector(openSettings), key: ",")
        menu.addItem(.separator())
        add(menu, "Quit Winklock", #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }

    private func refreshIcon() {
        statusItem.button?.image = Mascot.menuBarImage(paused: paused || attempts.isBlocked || problem != nil)
    }

    @objc private func togglePause() {
        paused.toggle()
        refreshIcon()
    }

    /// The full scan, animation and sound, without touching the password.
    @objc private func tryIt() {
        guard scan == nil else { return }
        if !start(sound: true, finished: { _ in }) { refuse("Face unlock did not start") }
    }

    @objc private func openSettings() {
        if let settings, settings.isRunning {
            NSRunningApplication(processIdentifier: settings.processIdentifier)?.activate()
            return
        }
        let p = Process()
        p.executableURL = Bundle.main.executableURL
        p.arguments = ["--settings"]
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.refreshIcon() } }
        do { try p.run(); settings = p } catch { log.error("Could not open settings") }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
