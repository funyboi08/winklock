import Foundation

/// What can be seen in one of Apple's password pop-ups.
public struct PromptFacts: Equatable, Sendable {
    public enum Kind: Sendable {
        /// Touch ID, with a button to use the password instead.
        case fingerprint
        /// Administrator rights and keychain questions.
        case administrator
        /// A question inside the window of an app, such as the lock screen of Passwords.
        case lockedApp
    }

    public var kind: Kind
    /// The labels of the hidden-text fields.
    public var passwordFields: [String] = []
    /// What is filled in in the normal text fields, such as the user name.
    public var textFields: [String] = []
    public var texts: [String] = []
    public var buttons: [String] = []
    public var checkboxes = 0

    public init(kind: Kind) { self.kind = kind }
}

/// Apple's own words in the language of the pop-up. A placeholder in them looks like `%1$@`.
public struct PromptWords: Sendable {
    public var usePassword = ["Use Password…", "Use Password..."]
    public var pin = ["PIN"]
    /// Sentences that ask for the password of the person who is logged in.
    public var ownPassword = ["Enter your password to continue with “%1$@”.", "Touch ID or enter your password to continue with “%1$@”."]
    public var loginKeychain = ["To allow this, enter the “%1$@” keychain password."]

    /// What an app says when it asks for the Mac password in its own window. It never says this otherwise.
    public var appIsLocked = ["Passwords Is Locked", "Touch ID or enter your password to continue.",
                              "Enter the password for the user “%@” to continue.", "Enter the password for the user “%@” to unlock.",
                              "Touch ID or enter your password to allow this.", "Enter your password to allow this.",
                              "Touch ID or enter your password to unlock.", "Enter your password to unlock."]
    /// The same, but it also asks for a user name.
    public var appAsksAdministrator = ["Touch ID or enter an administrator’s name and password to allow this.",
                                       "Enter an administrator’s name and password to allow this."]

    public init() {}
}

public enum PromptAction: Equatable, Sendable {
    /// Fill in the Mac password. If `confirm` is false, the person still chooses the button.
    case fill(confirm: Bool)
    case showPasswordField
    /// Not a question the Mac password belongs in.
    case leaveAlone(String)
}

/// Decides whether the Mac password belongs in a pop-up. Anything unclear is left alone.
public enum PromptRules {
    /// True if an app asks for the Mac password of this person now, and is not just showing its normal contents.
    public static func isLockScreen(_ facts: PromptFacts, words: PromptWords, userNames: [String]) -> Bool {
        guard facts.kind == .lockedApp, facts.passwordFields.count <= 1, facts.checkboxes == 0 else { return false }
        func says(_ sentences: [String]) -> Bool { facts.texts.contains { text in sentences.contains { contains(text, $0) } } }
        if facts.textFields.isEmpty { return says(words.appIsLocked) || (facts.passwordFields.isEmpty && says(words.appAsksAdministrator)) }
        return facts.textFields.count == 1 && isOwner(facts.textFields[0], userNames) && says(words.appAsksAdministrator)
    }

    private static func isOwner(_ name: String, _ userNames: [String]) -> Bool {
        userNames.contains(name.trimmingCharacters(in: .whitespaces))
    }

    public static func action(for facts: PromptFacts, words: PromptWords, userNames: [String]) -> PromptAction {
        if facts.kind == .lockedApp {
            guard isLockScreen(facts, words: words, userNames: userNames) else { return .leaveAlone("the app is not locked") }
            if !facts.passwordFields.isEmpty { return .fill(confirm: true) }
            return facts.buttons.isEmpty ? .leaveAlone("no password button") : .showPasswordField
        }
        guard let label = facts.passwordFields.first else {
            return facts.buttons.contains(where: words.usePassword.contains) ? .showPasswordField : .leaveAlone("no password field")
        }
        guard facts.passwordFields.count == 1 else { return .leaveAlone("asks for a new password") }
        guard !words.pin.contains(where: label.contains) else { return .leaveAlone("asks for a PIN") }
        // Only pop-ups for files and certificates offer to show or remember the password.
        guard facts.checkboxes == 0 else { return .leaveAlone("asks for another password") }

        if !facts.textFields.isEmpty {
            return facts.textFields.count == 1 && isOwner(facts.textFields[0], userNames) ? .fill(confirm: true) : .leaveAlone("asks for another account")
        }
        if facts.kind == .fingerprint { return .fill(confirm: true) }

        let keychain = words.loginKeychain.map { $0.replacingOccurrences(of: "%1$@", with: "login") }
        // Allow or Always Allow is a real choice, so it stays with the person.
        if facts.texts.contains(where: { text in keychain.contains { contains(text, $0) } }) { return .fill(confirm: false) }
        if facts.texts.contains(where: { text in words.ownPassword.contains { contains(text, $0) } }) { return .fill(confirm: true) }
        return .leaveAlone("asks for another password")
    }

    /// True if `text` contains `sentence`, with anything in place of its placeholders.
    static func contains(_ text: String, _ sentence: String) -> Bool {
        var rest = text[...]
        let parts = sentence.replacingOccurrences(of: "%2$@", with: "%1$@").replacingOccurrences(of: "%@", with: "%1$@").components(separatedBy: "%1$@").filter { !$0.isEmpty }
        for part in parts {
            guard let found = rest.range(of: part) else { return false }
            rest = rest[found.upperBound...]
        }
        return !parts.isEmpty
    }
}
