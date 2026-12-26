import Testing
@testable import WinklockCore

@Suite struct PasswordPopUps {
    private let names = ["sam", "Sam Example"]

    private func action(_ kind: PromptFacts.Kind, _ change: (inout PromptFacts) -> Void) -> PromptAction {
        var facts = PromptFacts(kind: kind)
        change(&facts)
        return PromptRules.action(for: facts, words: PromptWords(), userNames: names)
    }

    private func refuses(_ action: PromptAction) -> Bool { if case .leaveAlone = action { true } else { false } }

    @Test func fingerprintPopUpFirstNeedsItsPasswordField() {
        #expect(action(.fingerprint) { $0.buttons = ["Use Password…", "Cancel"] } == .showPasswordField)
        #expect(action(.fingerprint) { $0.passwordFields = ["Password"]; $0.buttons = ["OK", "Cancel"] } == .fill(confirm: true))
    }

    @Test func fingerprintOnlyPopUpIsLeftAlone() {
        #expect(refuses(action(.fingerprint) { $0.buttons = ["Cancel"] }))
        #expect(refuses(action(.fingerprint) { $0.buttons = ["Use App Code", "Cancel"] }))
    }

    @Test func administratorPopUpForTheOwnerIsFilled() {
        for name in ["Sam Example", "sam", " sam "] {
            #expect(action(.administrator) { $0.passwordFields = ["Password"]; $0.textFields = [name] } == .fill(confirm: true))
        }
    }

    @Test func otherAccountsAreLeftAlone() {
        for fields in [[""], ["root"], ["Sam"], ["sam", "server"]] {
            #expect(refuses(action(.administrator) { $0.passwordFields = ["Password"]; $0.textFields = fields }))
        }
    }

    @Test func pinsAndNewPasswordsAreLeftAlone() {
        #expect(refuses(action(.fingerprint) { $0.passwordFields = ["PIN"] }))
        #expect(refuses(action(.fingerprint) { $0.passwordFields = ["Password", "Verify"] }))
        #expect(refuses(action(.administrator) { $0.passwordFields = ["New Password:", "Verify:"]; $0.textFields = ["sam"] }))
    }

    @Test func passwordsOfFilesAreLeftAlone() {
        #expect(refuses(action(.administrator) { $0.passwordFields = ["Password:"]; $0.texts = ["Enter the password for “backup.p12”:"] }))
        // Even if the app that asks copies Apple's own sentence.
        #expect(refuses(action(.administrator) {
            $0.passwordFields = ["Password:"]
            $0.checkboxes = 1
            $0.texts = ["To allow this, enter the “login” keychain password."]
        }))
    }

    @Test func keychainQuestionIsFilledButNotAnswered() {
        #expect(action(.administrator) {
            $0.passwordFields = ["Password:"]
            $0.texts = ["Notes wants to access key “Notes” in your keychain.", "To allow this, enter the “login” keychain password."]
            $0.buttons = ["Always Allow", "Deny", "Allow"]
        } == .fill(confirm: false))
        #expect(refuses(action(.administrator) {
            $0.passwordFields = ["Password:"]
            $0.texts = ["To allow this, enter the “work” keychain password."]
        }))
    }

    @Test func lockedPasswordsAppIsOpened() {
        #expect(action(.lockedApp) {
            $0.texts = ["Passwords Is Locked", "Touch ID or enter your password to continue."]
            $0.buttons = ["Use Password…"]
        } == .showPasswordField)
        #expect(action(.lockedApp) {
            $0.texts = ["Enter the password for the user “Sam Example” to continue."]
            $0.passwordFields = ["Password"]
        } == .fill(confirm: true))
    }

    @Test func unlockedPasswordsAppIsNeverFilled() {
        // Editing a saved account, which also has a password field.
        #expect(refuses(action(.lockedApp) { $0.passwordFields = ["Password"]; $0.texts = ["User Name", "Website"] }))
        // Somebody named an entry like the lock screen. The search field gives the app away.
        #expect(refuses(action(.lockedApp) { $0.passwordFields = ["Password"]; $0.texts = ["Passwords Is Locked"]; $0.textFields = [""] }))
        #expect(refuses(action(.lockedApp) { $0.passwordFields = ["New", "Verify"]; $0.texts = ["Passwords Is Locked"] }))
        #expect(refuses(action(.lockedApp) { $0.buttons = ["Edit"]; $0.texts = ["Accounts"] }))
    }

    @Test func settingsSheetIsAnswered() {
        #expect(action(.lockedApp) {
            $0.texts = ["Privacy & Security", "Touch ID or enter your password to allow this."]
            $0.buttons = ["Use Password…", "Cancel"]
        } == .showPasswordField)
        #expect(action(.lockedApp) {
            $0.texts = ["Enter an administrator’s name and password to allow this."]
            $0.textFields = ["Sam Example"]; $0.passwordFields = ["Password"]; $0.buttons = ["Cancel", "Unlock"]
        } == .fill(confirm: true))
        #expect(refuses(action(.lockedApp) {
            $0.texts = ["Enter an administrator’s name and password to allow this."]
            $0.textFields = ["root"]; $0.passwordFields = ["Password"]
        }))
        // A name field next to a sentence that asks for no name is not Apple's sheet.
        #expect(refuses(action(.lockedApp) {
            $0.texts = ["Enter your password to allow this."]
            $0.textFields = ["sam"]; $0.passwordFields = ["Password"]
        }))
    }

    @Test func otherPasswordsInsideAppsAreLeftAlone() {
        for text in ["Enter your notes password to view this note.", "Enter the password for “sam@example.com”.",
                     "Enter the password for your Apple Account.", "Enter the password for the Wi-Fi network “Home”."] {
            #expect(refuses(action(.lockedApp) { $0.texts = [text]; $0.passwordFields = ["Password"]; $0.buttons = ["OK"] }))
        }
    }

    @Test func fingerprintOnlySheetsAreLeftAlone() {
        #expect(refuses(action(.lockedApp) { $0.texts = ["Save a passkey?", "Touch ID to Save Passkey"]; $0.buttons = ["Cancel"] }))
        #expect(refuses(action(.fingerprint) { $0.texts = ["Touch ID to allow this."]; $0.buttons = ["Cancel"] }))
    }

    @Test func sentencesMatchWithAnyAppName() {
        #expect(PromptRules.contains("Enter your password to continue with “Notes”.", "Enter your password to continue with “%1$@”."))
        #expect(!PromptRules.contains("Enter the password", "Enter your password to continue with “%1$@”."))
        #expect(!PromptRules.contains("anything", "%1$@"))
    }
}
