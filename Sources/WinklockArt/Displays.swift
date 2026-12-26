import AppKit
import ColorSync
import WinklockCore

/// The displays that are connected now, and the one to draw on.
public enum Displays {
    private static var online: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// Not listed while the lid is closed.
    private static var builtIn: CGDirectDisplayID? { online.first { CGDisplayIsBuiltin($0) != 0 } }

    public static var lidIsOpen: Bool { builtIn != nil }

    /// Every display except the MacBook's own, the main one first.
    public static var external: [Hardware] {
        online.filter { CGDisplayIsBuiltin($0) == 0 }
            .sorted { CGDisplayIsMain($0) > CGDisplayIsMain($1) }
            .compactMap { number in
                permanentID(number).map { Hardware(id: $0, name: screen(number)?.localizedName ?? "External display") }
            }
    }

    private static func permanentID(_ number: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// When displays are mirrored, macOS lists only the one being copied. Both show the same picture.
    private static func screen(_ number: CGDirectDisplayID) -> NSScreen? {
        let copied = CGDisplayMirrorsDisplay(number)
        let shown = copied == kCGNullDirectDisplay ? number : copied
        return NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == shown }
    }

    static func number(picked: Hardware?, cameraIsExternal: Bool) -> CGDirectDisplayID? {
        switch HardwareChoice.display(picked: picked, connected: external, lidIsOpen: lidIsOpen, cameraIsExternal: cameraIsExternal) {
        case .builtIn: return builtIn
        case .external(let display): return online.first { permanentID($0) == display.id }
        case nil: return nil
        }
    }

    static func screen(picked: Hardware?, cameraIsExternal: Bool) -> NSScreen? {
        number(picked: picked, cameraIsExternal: cameraIsExternal).flatMap(screen)
    }
}
