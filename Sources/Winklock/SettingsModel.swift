import AppKit
import AVFoundation
import FaceEngine
import ServiceManagement
import SwiftUI
import WinklockArt
import WinklockCore

final class SettingsModel: ObservableObject {
    @Published private(set) var configuration = Configuration()
    @Published private(set) var hasPassword = false
    @Published private(set) var cameraAllowed = false
    @Published private(set) var typingAllowed = false
    @Published private(set) var opensAtLogin = false
    @Published private(set) var wasUpdated = false
    /// What is plugged in now. Checked every second while the settings are open.
    @Published private(set) var cameras: [Hardware] = []
    @Published private(set) var displays: [Hardware] = []
    @Published private(set) var lidIsOpen = true
    @Published var enrolling: EnrolmentModel?
    @Published var changingPassword = false
    @Published var message: String?
    // Kept here rather than in @State, which needs a compiler plug-in that only full Xcode includes.
    @Published var passwordDraft = ""
    @Published var confirmingErase = false
    private var timer: Timer?

    init() {
        do { configuration = try Vault.loadConfiguration(); hasPassword = Vault.hasPassword } catch {
            // An older build owns the saved items. This build cannot read them, so start fresh.
            wasUpdated = true
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    var hasFace: Bool { configuration.profile != nil }
    var isSetUp: Bool { hasFace && hasPassword }
    var isReady: Bool { isSetUp && cameraAllowed && typingAllowed }

    private func refresh() {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<SettingsModel, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.cameraAllowed, AVCaptureDevice.authorizationStatus(for: .video) == .authorized)
        set(\.typingAllowed, LockScreen.mayType)
        set(\.opensAtLogin, SMAppService.mainApp.status == .enabled)
        set(\.cameras, Camera.external)
        set(\.displays, Displays.external)
        set(\.lidIsOpen, Displays.lidIsOpen)
    }

    func allowCamera() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { self.refresh() } }
        } else {
            openPrivacy("Privacy_Camera")
        }
    }

    func allowTyping() {
        LockScreen.askToType()
        openPrivacy("Privacy_Accessibility")
    }

    private func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    // MARK: - Face

    func startEnrolment(addingLook: Bool) {
        enrolling = EnrolmentModel(camera: { [weak self] in self?.configuration.camera }) { [weak self] profile, canWink in
            self?.save(profile, canWink: canWink, addingLook: addingLook) ?? false
        }
    }

    /// Cancel before the end, or Done afterwards.
    func closeEnrolment() {
        enrolling?.stop()
        enrolling = nil
    }

    private func save(_ new: FaceProfile, canWink: Bool, addingLook: Bool) -> Bool {
        var next = configuration
        if addingLook, var old = next.profile, old.revision == new.revision, old.looks.count < FaceProfile.maxLooks {
            old.looks += new.looks
            old.eyes = new.eyes
            next.profile = old
        } else {
            next.profile = new
        }
        if !canWink, next.mode == .winkOnly { next.mode = .winkOrBlink }
        return store(next)
    }

    // MARK: - Password and options

    func savePassword(_ password: String) {
        guard Owner.passwordIsCorrect(password) else {
            message = "That is not the password for this Mac. Please try again."
            return
        }
        do {
            try Vault.savePassword(password)
            hasPassword = true
            changingPassword = false
            message = nil
            if isSetUp, !opensAtLogin { setOpensAtLogin(true) }
        } catch { message = "The password could not be saved to your Keychain." }
    }

    func update(_ change: (inout Configuration) -> Void) {
        var next = configuration
        change(&next)
        store(next)
    }

    @discardableResult
    private func store(_ next: Configuration) -> Bool {
        do {
            try Vault.save(next)
            configuration = next
            message = nil
            return true
        } catch {
            message = "Your settings could not be saved to your Keychain."
            return false
        }
    }

    func setOpensAtLogin(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch {
            message = "Move Winklock to your Applications folder, then try this again."
        }
        refresh()
    }

    func eraseEverything() {
        let erased = Vault.eraseEverything()
        try? SMAppService.mainApp.unregister()
        configuration = Configuration()
        hasPassword = false
        message = erased ? nil : "Your Keychain did not let Winklock remove everything. Open Keychain Access and delete the Winklock items."
        refresh()
    }
}

/// Runs the camera and the enrolment, and keeps the times that drive the animation.
final class EnrolmentModel: ObservableObject {
    enum Phase { case intro, scanning, circleDone, eyes, saved, failed }

    @Published private(set) var phase: Phase = .intro
    @Published private(set) var enrolment = Enrolment()
    @Published private(set) var offersSkip = false

    /// When each mark lit up, and when the current phase began. Read by the drawing code.
    private(set) var litAt = [Date?](repeating: nil, count: Enrolment.markCount)
    private(set) var phaseBegan = Date()
    /// When each of the two winks or blinks was seen.
    private(set) var closedAt = [Date?](repeating: nil, count: 2)
    /// The head direction, smoothed so the guide lines glide.
    private(set) var direction = CGPoint.zero

    private let save: (FaceProfile, Bool) -> Bool
    private var stepBegan = Date()
    private let engine = WLFaceEngine()
    /// Made when the scan starts, so it follows the camera picked on the first page.
    private(set) lazy var camera = Camera(pickedCamera()) { [weak self] buffer, _ in self?.process(buffer) }
    private let pickedCamera: () -> Hardware?

    /// `save` stores the finished face and says whether that worked.
    init(camera: @escaping () -> Hardware?, save: @escaping (FaceProfile, Bool) -> Bool) {
        pickedCamera = camera
        self.save = save
    }

    func start() {
        do {
            try camera.start()
            enter(.scanning)
        } catch { enter(.failed) }
    }

    func stop() { camera.stop() }

    func skip() {
        offersSkip = false
        enrolment.step == .circle ? enrolment.skipCircle() : enrolment.skipEyes()
        update(from: enrolment.step == .eyes ? .circle : .eyes)
    }

    private func enter(_ next: Phase) {
        phaseBegan = Date()
        phase = next
    }

    /// Runs on the camera queue.
    private func process(_ buffer: CVPixelBuffer) {
        let faces = engine.faces(in: buffer).compactMap { f in
            f.printValues.map {
                EnrolmentSample(print: $0, revision: f.printRevision, quality: f.quality, yaw: f.yaw, pitch: f.pitch,
                                faceWidth: f.box.width, leftEye: f.leftEye, rightEye: f.rightEye)
            }
        }
        DispatchQueue.main.sync {
            // The face is not judged while the "scan complete" moment plays.
            guard phase == .scanning || phase == .eyes else { return }
            let before = enrolment.step
            enrolment.add(faces)
            direction.x += (enrolment.direction.x - direction.x) * 0.35
            direction.y += (enrolment.direction.y - direction.y) * 0.35
            update(from: before)
        }
    }

    private func update(from before: Enrolment.Step) {
        let now = Date()
        for i in litAt.indices where litAt[i] == nil && enrolment.marks[i] { litAt[i] = now }
        for i in closedAt.indices where closedAt[i] == nil && enrolment.closuresSeen > i { closedAt[i] = now }
        if enrolment.step != before {
            stepBegan = now
            offersSkip = false
        } else if !offersSkip, enrolment.step == .circle || enrolment.step == .eyes, now.timeIntervalSince(stepBegan) > 14 {
            offersSkip = true
        }
        guard enrolment.step != before else { return }
        if enrolment.step == .eyes {
            enter(.circleDone)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) { [weak self] in
                guard let self, self.phase == .circleDone else { return }
                self.stepBegan = Date()
                self.enter(.eyes)
            }
        } else if enrolment.step == .done, let profile = enrolment.profile {
            let next: Phase = save(profile, enrolment.learnedWink) ? .saved : .failed
            stop()
            // Let the second half of the ring finish before the tick.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.enter(next) }
        }
    }
}
