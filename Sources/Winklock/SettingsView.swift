import SwiftUI
import WinklockArt
import WinklockCore

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            if let enrolment = model.enrolling {
                EnrolmentView(model: enrolment, settings: model, close: model.closeEnrolment)
            } else if model.changingPassword {
                PasswordView(model: model)
            } else {
                header
                if model.isReady { OptionsView(model: model) } else { SetupView(model: model) }
            }
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        VStack(spacing: 6) {
            MascotView(mood: model.isReady ? .unlocked : .looking, size: 84).frame(width: 84, height: 84)
            Text(model.isReady ? "Face unlock is on" : "Set up Winklock").font(.title2.bold())
            Text(model.isReady ? "On the lock screen, tap the face icon, then wink." : "Four quick steps. Everything stays on this Mac.")
                .foregroundStyle(.secondary)
            if model.wasUpdated, !model.isSetUp {
                Text("Winklock was updated, so macOS protects your old face and password from it. Please add them again.")
                    .font(.callout).multilineTextAlignment(.center).padding(.top, 4)
            }
            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center).padding(.top, 4)
            }
        }
        .padding(.horizontal, 28).padding(.top, 30).padding(.bottom, 4)
    }
}

// MARK: - Setup

private struct SetupView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 10) {
            row("Allow the camera", "Used only while looking for you.", done: model.cameraAllowed, action: "Allow", run: model.allowCamera)
            row("Allow Accessibility", "Lets Winklock enter your password on the lock screen.", done: model.typingAllowed, action: "Allow", run: model.allowTyping)
            row("Add your face", "Saved as numbers, not as photos.", done: model.hasFace, enabled: model.cameraAllowed, action: "Start") {
                model.startEnrolment(addingLook: false)
            }
            row("Add your Mac password", "Kept in your Keychain, on this Mac only.", done: model.hasPassword, action: "Add") {
                model.changingPassword = true
            }
        }
        .padding(24)
    }

    private func row(_ title: String, _ detail: String, done: Bool, enabled: Bool = true, action: String, run: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .accessibilityLabel(done ? "Done" : "Not done")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if !done { Button(action, action: run).disabled(!enabled).accessibilityLabel(title) }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct PasswordView: View {
    @ObservedObject var model: SettingsModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your Mac password").font(.title2.bold())
            Text("macOS has no face unlock of its own, so Winklock enters this password for you on the lock screen. It is encrypted in your Keychain, and Winklock never connects to the internet.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField("Password", text: $model.passwordDraft).textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
            if let message = model.message { Text(message).foregroundStyle(.red).font(.callout) }
            HStack {
                Spacer()
                Button("Cancel") { model.message = nil; model.passwordDraft = ""; model.changingPassword = false }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(model.passwordDraft.isEmpty)
            }
        }
        .padding(28).padding(.top, 10)
        .onAppear { focused = true }
    }

    private func save() {
        let password = model.passwordDraft
        model.passwordDraft = ""
        model.savePassword(password)
    }
}

// MARK: - Options

private struct OptionsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker("Unlock when I", selection: binding(\.mode)) {
                    Text("Wink or blink").tag(LivenessMode.winkOrBlink)
                    Text("Wink only").tag(LivenessMode.winkOnly)
                    Text("Just look").tag(LivenessMode.lookOnly)
                }
                if model.configuration.mode == .lookOnly {
                    Label("Less secure: a photo of you could unlock this Mac.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.callout)
                }
                Picker("Face match", selection: binding(\.strictness)) {
                    Text("Standard").tag(Strictness.standard)
                    Text("Strict").tag(Strictness.high)
                    Text("Extra strict").tag(Strictness.maximum)
                }
                Toggle(isOn: Binding(get: { model.configuration.forApps ?? false }, set: { on in model.update { $0.forApps = on } })) {
                    Text("Use when apps or macOS ask for your password")
                    Text(model.configuration.mode == .winkOnly ? "Wink to approve. The camera turns on by itself."
                        : "Wink or blink twice to approve. The camera turns on by itself.")
                }
                Toggle("Play sounds", isOn: binding(\.sound))
                Toggle("Play the unlock animation", isOn: Binding(
                    get: { model.configuration.animation ?? true },
                    set: { on in model.update { $0.animation = on } }))
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
            } footer: {
                Text(model.opensAtLogin ? "After a restart, type your password once. Then face unlock works."
                    : "Turn on Open at login to have face unlock after a restart.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                HardwarePicker(title: "Camera", own: "MacBook camera", connected: model.cameras, picked: model.pickedCamera)
                HardwarePicker(title: "Show face unlock on", own: "MacBook screen", connected: model.displays, picked: model.pickedDisplay)
            } footer: {
                Text(model.hardwareNote)
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                LabeledContent("Your face") {
                    HStack {
                        if looks < FaceProfile.maxLooks { Button("Add a Look") { model.startEnrolment(addingLook: true) } }
                        Button("Redo") { model.startEnrolment(addingLook: false) }
                    }
                }
                LabeledContent("Mac password") { Button("Change") { model.changingPassword = true } }
                Button("Remove My Face and Password", role: .destructive) { model.confirmingErase = true }
            } footer: {
                Text("\(looks) of \(FaceProfile.maxLooks) looks saved. If Winklock misses you, add a look or set Face match to Standard.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .confirmationDialog("Remove your face and password from Winklock?", isPresented: $model.confirmingErase) {
            Button("Remove", role: .destructive, action: model.eraseEverything)
        } message: { Text("Face unlock turns off until you set it up again.") }
    }

    private var looks: Int { model.configuration.profile?.looks.count ?? 0 }

    private func binding<T>(_ path: WritableKeyPath<Configuration, T>) -> Binding<T> {
        Binding(get: { model.configuration[keyPath: path] }, set: { value in model.update { $0[keyPath: path] = value } })
    }
}
