import AppKit
import ApplicationServices
import WinklockCore

/// Puts the Mac password into one of Apple's pop-ups. It talks to that program directly, so the password
/// cannot end up in another app, even if something else comes to the front.
enum PromptFiller {
    enum Result: Equatable {
        /// Filled in. If `confirmed` is false, the person still chooses the button.
        case filled(confirmed: Bool)
        case leftAlone(String)
        case failed(String)
    }

    private static let queue = DispatchQueue(label: "io.github.winklock.prompt", qos: .userInitiated)

    /// `finished` is called on the main queue.
    static func fill(_ prompt: PasswordPrompt, finished: @escaping (Result) -> Void) {
        queue.async {
            let result = run(prompt)
            DispatchQueue.main.async { finished(result) }
        }
    }

    /// Whether the Mac password can answer this now. Some questions take only a finger, and then the camera
    /// need not turn on. Nil means yes. `finished` is called on the main queue.
    static func whyNotAnswer(_ prompt: PasswordPrompt, describe: Bool, finished: @escaping (String?) -> Void) {
        queue.async {
            // A question has few parts, so the normal contents of an app need not be read to the end.
            let page = Page(prompt, limit: 120)
            var reason: String?
            if page.isCut {
                reason = "too much on the screen"
            } else if case .leaveAlone(let why) = PromptRules.action(for: page.facts, words: .system, userNames: names) {
                reason = why
            }
            // A sheet that was not understood is worth knowing about, once.
            let isNewSheet = page.isSheet && page.parts != lastSheet
            if page.isSheet { lastSheet = page.parts }
            if reason != nil, describe || isNewSheet { page.describe() }
            DispatchQueue.main.async { finished(reason) }
        }
    }

    private static var lastSheet: [String] = []
    private static let names = [NSUserName(), NSFullUserName()]

    private static func run(_ prompt: PasswordPrompt) -> Result {
        let words = PromptWords.system, start = Date()
        var prompt = prompt
        var page = Page(prompt), action = PromptRules.action(for: page.facts, words: words, userNames: names)

        if action == .showPasswordField {
            // The answer to a press is not reliable. What counts is whether the field appears.
            let button = page.buttons.first { words.usePassword.contains($0.title) } ?? (prompt.kind == .lockedApp && page.buttons.count == 1 ? page.buttons[0] : nil)
            if let button = button?.element {
                // It is pressed at once. Only the answer comes late, so do not wait for it.
                AXUIElementSetMessagingTimeout(button, 0.15)
                AXUIElementPerformAction(button, kAXPressAction as CFString)
            }
            let deadline = Date().addingTimeInterval(2)
            repeat {
                usleep(30_000)
                page = Page(prompt)
                // The app may hand the question over to a pop-up of macOS.
                if prompt.kind == .lockedApp, page.passwordField == nil, let popUp = PasswordPrompt.openPopUps.first {
                    prompt = popUp
                    page = Page(prompt)
                }
            } while page.facts.passwordFields.isEmpty && Date() < deadline
            // A new field may still be emptied while it gets ready. It is ready once the cursor is in it.
            usleep(80_000)
            for _ in 0..<6 where page.passwordField?.value(kAXFocusedAttribute) as? Bool != true { usleep(40_000) }
            page = Page(prompt)
            action = PromptRules.action(for: page.facts, words: words, userNames: names)
        }

        switch action {
        case .showPasswordField:
            page.describe()
            return .failed("no password field appeared")
        case .leaveAlone(let reason):
            page.describe()
            return .leftAlone(reason)
        case .fill(let confirm):
            guard let field = page.passwordField else { return .failed("no password field") }
            // Last checks, directly before the password is used.
            guard !LockScreen.isLocked, prompt.isGenuine else { return .failed("the pop-up changed") }
            var owner = prompt.pid
            guard AXUIElementGetPid(field, &owner) == .success, owner == prompt.pid || PasswordPrompt.isFromApple(owner) else {
                return .failed("the field belongs to another program")
            }
            let entered = (try? Vault.withPassword { enter($0, into: field, of: owner, button: page.confirmButton) }) ?? nil
            guard entered == true else {
                page.describe()
                return .failed("the password could not be filled in")
            }
            let length = count(field) ?? 0
            log.notice("Password filled in after \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            return .filled(confirmed: confirm && press(page.confirmButton, field, of: owner, in: prompt, length: length))
        }
    }

    // MARK: - Filling in

    private static func enter(_ password: [UniChar], into field: AXUIElement, of pid: pid_t, button: AXUIElement?) -> Bool {
        guard !password.isEmpty else { return false }
        // Setting the text directly is best: no key presses at all.
        if field.value(kAXFocusedAttribute) as? Bool != true {
            AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            usleep(60_000)
        }
        // Nil if the field does not tell.
        func isComplete() -> Bool {
            (button?.value(kAXEnabledAttribute) as? Bool ?? true) && (count(field).map { $0 == password.count } ?? true)
        }
        var set = AXError.failure
        for _ in 0..<5 {
            set = password.withUnsafeBufferPointer { p -> AXError in
                let text = CFStringCreateWithCharactersNoCopy(nil, p.baseAddress, p.count, kCFAllocatorNull)!
                return AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text)
            }
            guard set == .success else { break }
            // It must be there, and still be there a moment later.
            usleep(50_000)
            guard isComplete() else { continue }
            usleep(50_000)
            if isComplete() { return true }
        }

        // Otherwise type, with key presses that go only to this program.
        log.notice("Setting the text did not work (\(set.rawValue)), typing instead")
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        usleep(40_000)
        let source = CGEventSource(stateID: .privateState)
        for start in stride(from: 0, to: password.count, by: 20) {
            let part = Array(password[start..<min(start + 20, password.count)])
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                event?.postToPid(pid)
            }
            usleep(10_000)
        }
        usleep(80_000)
        return count(field) == password.count
    }

    /// How many characters the field holds. The text itself is always hidden.
    private static func count(_ field: AXUIElement) -> Int? {
        (field.value(kAXNumberOfCharactersAttribute) as? Int) ?? (field.value(kAXValueAttribute) as? String)?.utf16.count
    }

    /// Sends the password. False if it is still there, so the person has to choose the button.
    private static func press(_ button: AXUIElement?, _ field: AXUIElement, of owner: pid_t, in prompt: PasswordPrompt, length: Int) -> Bool {
        /// Once the password was taken, the field is empty or gone.
        func isTaken(within seconds: Double) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            repeat {
                usleep(50_000)
                if (count(field) ?? 0) == 0 { return true }
            } while Date() < end
            return false
        }
        func pressReturn(_ pid: pid_t) {
            AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.postToPid(pid) }
        }
        if let button {
            AXUIElementSetMessagingTimeout(button, 0.3)
            switch AXUIElementPerformAction(button, kAXPressAction as CFString) {
            case .success: return true
            // No answer in time. It may have worked all the same.
            case .cannotComplete: return isTaken(within: 4)
            default: break
            }
        }
        // The pop-ups take the Return key, and say yes to "confirm" without doing anything. In the apps it is the other way
        // round: a helper of macOS draws their password field, and it takes "confirm" but no keys from another program.
        guard prompt.kind == .lockedApp else {
            pressReturn(owner)
            return isTaken(within: 4)
        }
        if AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success, isTaken(within: 2.5) { return true }
        // Only if nothing happened at all. A password that was refused is not sent again.
        guard count(field) == length else { return true }
        log.notice("Confirming did nothing, pressing Return instead")
        pressReturn(prompt.pid)
        return isTaken(within: 4)
    }

    // MARK: - Reading the pop-up

    private struct Page {
        var facts: PromptFacts
        var passwordField: AXUIElement?
        var confirmButton: AXUIElement?
        var buttons: [(title: String, element: AXUIElement)] = []
        private var outline: [String] = []
        var parts: [String] { outline }
        private(set) var isSheet = false
        private let limit: Int
        /// There was more to read.
        private(set) var isCut = false

        init(_ prompt: PasswordPrompt, limit: Int = 300) {
            self.limit = limit
            facts = PromptFacts(kind: prompt.kind)
            let app = AXUIElementCreateApplication(prompt.pid)
            AXUIElementSetMessagingTimeout(app, 1)
            var windows = app.value(kAXWindowsAttribute) as? [AXUIElement] ?? []
            if windows.isEmpty, let focused = app.element(kAXFocusedWindowAttribute) { windows = [focused] }
            if prompt.kind == .lockedApp {
                // A sheet is in front of everything else in its window.
                let sheets = Self.sheets(in: windows, focused: app.element(kAXFocusedWindowAttribute))
                isSheet = !sheets.isEmpty
                if isSheet || prompt.asksInSheets { windows = sheets }
            }
            for window in windows {
                if confirmButton == nil { confirmButton = window.element(kAXDefaultButtonAttribute) }
                read(window, depth: 0)
            }
        }

        /// The sheets and dialogs that are open. A part of an app that runs on its own puts its sheet deeper into the window.
        private static func sheets(in windows: [AXUIElement], focused: AXUIElement?) -> [AXUIElement] {
            var found: [AXUIElement] = [], next = windows + [focused].compactMap { $0 }, looked = 0
            for _ in 0..<6 {
                var deeper: [AXUIElement] = []
                for element in next where looked < 80 {
                    looked += 1
                    AXUIElementSetMessagingTimeout(element, 1)
                    let role = element.value(kAXRoleAttribute) as? String ?? "", subrole = element.value(kAXSubroleAttribute) as? String
                    if role == kAXSheetRole || (role == kAXWindowRole && (subrole == kAXDialogSubrole || subrole == kAXSystemDialogSubrole)) {
                        if !found.contains(where: { CFEqual($0, element) }) { found.append(element) }
                    } else if !contents.contains(role) {
                        deeper += element.value(kAXChildrenAttribute) as? [AXUIElement] ?? []
                    }
                }
                next = deeper
            }
            return found
        }

        private mutating func read(_ element: AXUIElement, depth: Int) {
            guard depth < 24, outline.count < limit else { return isCut = true }
            AXUIElementSetMessagingTimeout(element, 1)
            let role = element.value(kAXRoleAttribute) as? String ?? "?", subrole = element.value(kAXSubroleAttribute) as? String ?? ""
            outline.append(String(repeating: " ", count: depth) + role + (subrole.isEmpty ? "" : "/" + subrole))
            // What people and websites wrote is never read, so it cannot pass for a question of macOS.
            if facts.kind == .lockedApp, Self.contents.contains(role) { return }
            func text(_ names: String...) -> String { names.compactMap { element.value($0) as? String }.first { !$0.isEmpty } ?? "" }

            if subrole == kAXSecureTextFieldSubrole {
                facts.passwordFields.append(text(kAXPlaceholderValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute))
                if passwordField == nil { passwordField = element }
            } else if role == kAXTextFieldRole || role == kAXComboBoxRole {
                facts.textFields.append(text(kAXValueAttribute))
            } else if role == kAXStaticTextRole {
                facts.texts.append(text(kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute))
            } else if role == kAXCheckBoxRole {
                facts.checkboxes += 1
            } else if role == kAXButtonRole, !Self.windowButtons.contains(subrole) {
                let title = text(kAXTitleAttribute, kAXDescriptionAttribute)
                facts.buttons.append(title)
                buttons.append((title, element))
            }
            for child in element.value(kAXChildrenAttribute) as? [AXUIElement] ?? [] { read(child, depth: depth + 1) }
        }

        private static let contents: Set = ["AXWebArea", kAXTableRole, kAXOutlineRole, kAXListRole, kAXBrowserRole, kAXGridRole, kAXTextAreaRole, kAXToolbarRole]
        private static let windowButtons: Set = [kAXCloseButtonSubrole, kAXMinimizeButtonSubrole, kAXZoomButtonSubrole, kAXFullScreenButtonSubrole]

        /// For finding out why a pop-up was not understood. Only the kinds of parts, never what they say.
        func describe() {
            log.notice("Parts\(isCut ? " (not all)" : "", privacy: .public): \(outline.prefix(60).joined(separator: ", "), privacy: .public)")
        }
    }
}

private extension AXUIElement {
    func value(_ name: String) -> AnyObject? {
        var result: AnyObject?
        return AXUIElementCopyAttributeValue(self, name as CFString, &result) == .success ? result : nil
    }

    func element(_ name: String) -> AXUIElement? {
        guard let v = value(name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
}

private extension PromptWords {
    /// Read from the programs themselves, so this works in every language of macOS.
    static let system: PromptWords = {
        var words = PromptWords()
        let security = "/System/Library/Frameworks/Security.framework/Versions/A/MachServices/SecurityAgent.bundle/Contents/Resources/Localizable.loctable"
        let touch = "/System/Library/Frameworks/LocalAuthentication.framework/Support/coreautha.bundle/Contents/Resources/UIAgent.loctable"
        let a = table(security), b = table(touch)
        words.usePassword += [a["Use Password..."], b["USE_PASSWORD"]].compactMap { $0 }
        words.pin += [a["PIN"], b["PIN_LABEL"]].compactMap { $0 }
        words.ownPassword += ["Enter your password to allow this.", "Enter your password to continue with the script.",
                              "Touch ID or enter your password to allow this."].compactMap { a[$0] }
        words.loginKeychain += [a["To allow this, enter the “%1$@” keychain password."]].compactMap { $0 }
        // Safari's parts, which the Passwords app is made of, keep one folder for each language.
        let c = folder("/System/Library/PrivateFrameworks/PasswordManagerUI.framework")
        words.appIsLocked += (["Passwords Is Locked (Label)"] + words.appIsLocked.dropFirst()).compactMap { c[$0] }
        // The lock screen and the sheet that macOS gives to its own apps, such as System Settings.
        let d = table("/System/Library/PrivateFrameworks/LocalAuthenticationUI.framework/Versions/A/Resources/Localizable.loctable")
        words.appIsLocked += ["AUTH_SUBTITLE_TID", "AUTH_SUBTITLE_PWD", "AUTH_SUBTITLE_WATCH",
                              "SHEET_AUTH_SUBTITLE_TID_PWD", "SHEET_AUTH_SUBTITLE_PWD", "SHEET_AUTH_SUBTITLE_WATCH_PWD"].compactMap { d[$0] }
        words.appAsksAdministrator += ["SHEET_AUTH_SUBTITLE_TID_PWD_ADMIN", "SHEET_AUTH_SUBTITLE_PWD_ADMIN", "SHEET_AUTH_SUBTITLE_WATCH_PWD_ADMIN"].compactMap { d[$0] }
        words.usePassword += [d["SHEET_AUTH_USE_PWD"]].compactMap { $0 }
        // Notes that are locked with the Mac password, not with a password of their own.
        for path in ["/System/Library/PrivateFrameworks/NotesShared.framework/Versions/A/Resources/Localizable.loctable",
                     "/System/Applications/Notes.app/Contents/Resources/Localizable.loctable"] {
            words.appIsLocked += table(path).filter { $0.key.contains("login password for “") }.values
        }
        return words
    }()

    private static func folder(_ path: String) -> [String: String] {
        guard let bundle = Bundle(path: path),
              let language = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: Locale.preferredLanguages).first,
              let file = bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language),
              let words = NSDictionary(contentsOfFile: file) as? [String: Any] else { return [:] }
        return words.compactMapValues { $0 as? String }
    }

    private static func table(_ path: String) -> [String: String] {
        guard let all = NSDictionary(contentsOfFile: path) as? [String: Any],
              let language = Bundle.preferredLocalizations(from: Array(all.keys), forPreferences: Locale.preferredLanguages).first,
              let words = all[language] as? [String: Any] else { return [:] }
        return words.compactMapValues { $0 as? String }
    }
}
