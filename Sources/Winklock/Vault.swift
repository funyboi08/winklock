import Foundation
import LocalAuthentication
import OpenDirectory
import Security
import WinklockCore

struct Configuration: Codable, Equatable {
    var profile: FaceProfile?
    var mode: LivenessMode = .winkOrBlink
    var strictness: Strictness = .high
    var sound = true
    /// Nil means on.
    var animation: Bool?
    /// Nil means the MacBook's own camera and screen.
    var camera: Hardware?
    var display: Hardware?
    /// Face unlock for the password pop-ups of apps. Nil means off.
    var forApps: Bool?
}

/// Two items in the login Keychain: the configuration (with the face template) and the Mac password.
/// macOS lets only this exact build of Winklock read them without asking.
enum Vault {
    enum Failure: Error {
        /// The items belong to another build, for example after an update.
        case otherBuild
        case keychain(OSStatus)
    }

    private static let service = "io.github.winklock"

    /// Keychain questions would be confusing in the settings and could cover the lock screen.
    static func neverPrompt() { SecKeychainSetUserInteractionAllowed(false) }

    static func loadConfiguration() throws -> Configuration {
        guard let data = try read("configuration") else { return Configuration() }
        return (try? JSONDecoder().decode(Configuration.self, from: data)) ?? Configuration()
    }

    static func save(_ configuration: Configuration) throws {
        try write("configuration", JSONEncoder().encode(configuration), label: "Winklock settings")
    }

    /// True only if this build can really read it. An item left by an older build does not count.
    static var hasPassword: Bool { (try? withPassword { !$0.isEmpty }) == true }

    static func savePassword(_ password: String) throws {
        try write("password", Data(password.utf8), label: "Winklock unlock password")
    }

    /// Hands the password to `body` as UTF-16 and wipes the copies afterwards.
    static func withPassword<T>(_ body: ([UniChar]) -> T) throws -> T? {
        guard var data = try read("password") else { return nil }
        var units = Array(String(decoding: data, as: UTF8.self).utf16)
        defer {
            data.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) }
            units.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) }
        }
        return body(units)
    }

    /// Returns false if something could not be removed.
    static func eraseEverything() -> Bool {
        ["configuration", "password"].map(delete).allSatisfy { $0 }
    }

    // MARK: - Keychain

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private static func read(_ account: String) throws -> Data? {
        var q = query(account), result: CFTypeRef?
        q[kSecReturnData] = true
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled: throw Failure.otherBuild
        default: throw Failure.keychain(status)
        }
    }

    /// SecItemDelete refuses items made by an older build. This call removes those too.
    private static func delete(_ account: String) -> Bool {
        var q = query(account), item: CFTypeRef?
        q[kSecReturnRef] = true
        let found = SecItemCopyMatching(q as CFDictionary, &item)
        if found == errSecItemNotFound { return true }
        guard found == errSecSuccess, let item, CFGetTypeID(item) == SecKeychainItemGetTypeID() else { return false }
        return SecKeychainItemDelete(item as! SecKeychainItem) == errSecSuccess
    }

    /// Always makes a new item. An item can only be read by the build that created it, but macOS lets any
    /// build change what is inside. Updating one from an older build would look fine and then be unreadable.
    private static func write(_ account: String, _ data: Data, label: String) throws {
        guard delete(account) else { throw Failure.otherBuild }
        var item = query(account)
        item[kSecValueData] = data
        item[kSecAttrLabel] = label
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure.keychain(added) }
        // Setup must never look finished when the lock screen could not use it.
        guard try read(account) == data else { throw Failure.keychain(errSecDecode) }
    }
}

enum Owner {
    /// Asks macOS whether this is the current user's login password.
    static func passwordIsCorrect(_ password: String) -> Bool {
        guard let node = try? ODNode(session: .default(), type: ODNodeType(kODNodeTypeAuthentication)),
              let user = try? node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil) else { return false }
        return (try? user.verifyPassword(password)) != nil
    }

    /// Touch ID, or the Mac password. Never face unlock.
    static func confirm(_ reason: String, then: @escaping (Bool) -> Void) {
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { then(ok) }
        }
    }
}
