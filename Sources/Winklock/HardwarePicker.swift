import SwiftUI
import WinklockCore

/// A menu of the MacBook's own device and everything that is plugged in now. It updates by itself.
struct HardwarePicker: View {
    let title: String
    let own: String
    let connected: [Hardware]
    @Binding var picked: Hardware?

    var body: some View {
        Picker(title, selection: Binding(get: { picked?.find(in: connected) ?? picked }, set: { picked = $0 })) {
            Text(own).tag(Hardware?.none)
            ForEach(connected, id: \.id) { Text($0.name).tag(Hardware?.some($0)) }
            if let picked, picked.find(in: connected) == nil {
                Text("\(picked.name) (not connected)").tag(Hardware?.some(picked))
            }
        }
    }
}

extension SettingsModel {
    var pickedCamera: Binding<Hardware?> { Binding(get: { self.configuration.camera }, set: { new in self.update { $0.camera = new } }) }
    var pickedDisplay: Binding<Hardware?> { Binding(get: { self.configuration.display }, set: { new in self.update { $0.display = new } }) }

    /// What the person should know about the current choice.
    var hardwareNote: String {
        let camera = configuration.camera, display = configuration.display
        if let camera, camera.find(in: cameras) == nil {
            return lidIsOpen ? "\(camera.name) is not connected, so the MacBook camera is used until it is back."
                : "\(camera.name) is not connected. Plug it in, or open the lid."
        }
        if camera == nil, !lidIsOpen { return "The lid is closed, so the MacBook camera is covered. Pick a webcam here, or open the lid." }
        if let display, display.find(in: displays) == nil { return "\(display.name) is not connected, so another screen is used until it is back." }
        if camera != nil { return "If this camera misses you, use Add a Look with it. A webcam is a little less safe, because someone could swap it for a fake one." }
        return "Plug in a webcam or a monitor and it appears here."
    }
}
