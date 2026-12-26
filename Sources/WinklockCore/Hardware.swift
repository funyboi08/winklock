/// A camera or display that was picked in the settings.
public struct Hardware: Codable, Hashable, Sendable {
    /// The permanent ID macOS gives it.
    public var id: String
    /// Kept so the settings can still name it while it is unplugged.
    public var name: String
    public var model: String?

    public init(id: String, name: String, model: String? = nil) {
        self.id = id
        self.name = name
        self.model = model
    }

    /// The same device among those connected now. Many webcams get a new ID in another USB port, so the
    /// only one of the same model counts too.
    public func find(in connected: [Hardware]) -> Hardware? {
        if let same = connected.first(where: { $0.id == id }) { return same }
        guard let model else { return nil }
        let alike = connected.filter { $0.model == model && $0.name == name }
        return alike.count == 1 ? alike[0] : nil
    }
}

/// Decides which camera and which display to use. In every choice, nil means the MacBook's own.
public enum HardwareChoice: Equatable, Sendable {
    case builtIn
    case external(Hardware)

    /// An external camera is used only if it was picked. A different one that someone plugs in never is.
    public static func camera(picked: Hardware?, connected: [Hardware], builtInIsReady: Bool) -> HardwareChoice? {
        if let camera = picked?.find(in: connected) { return .external(camera) }
        return builtInIsReady ? .builtIn : nil
    }

    /// `connected` lists the external displays, the main one first. Nil means there is nowhere to show
    /// face unlock, or no camera that could see you.
    public static func display(picked: Hardware?, connected: [Hardware], lidIsOpen: Bool, cameraIsExternal: Bool) -> HardwareChoice? {
        // With the lid closed, the MacBook's camera is covered.
        guard lidIsOpen || cameraIsExternal else { return nil }
        if let display = picked?.find(in: connected) { return .external(display) }
        if lidIsOpen { return .builtIn }
        return connected.first.map { .external($0) }
    }
}
