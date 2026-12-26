import Foundation
import Testing
@testable import WinklockCore

@Suite struct HardwareRules {
    private let webcam = Hardware(id: "usb-1", name: "Webcam", model: "UVC 046d:0825")
    private let other = Hardware(id: "usb-9", name: "Capture Box", model: "UVC 534d:2109")
    private let monitor = Hardware(id: "A", name: "Monitor"), second = Hardware(id: "B", name: "Second")

    @Test func builtInCameraIsTheDefault() {
        #expect(HardwareChoice.camera(picked: nil, connected: [], builtInIsReady: true) == .builtIn)
        #expect(HardwareChoice.camera(picked: nil, connected: [webcam], builtInIsReady: true) == .builtIn)
    }

    @Test func aCameraNobodyPickedIsNeverUsed() {
        #expect(HardwareChoice.camera(picked: nil, connected: [other], builtInIsReady: false) == nil)
        #expect(HardwareChoice.camera(picked: webcam, connected: [other], builtInIsReady: false) == nil)
        #expect(HardwareChoice.camera(picked: webcam, connected: [other], builtInIsReady: true) == .builtIn)
    }

    @Test func pickedCameraIsUsedAndFallsBackWhenUnplugged() {
        #expect(HardwareChoice.camera(picked: webcam, connected: [other, webcam], builtInIsReady: true) == .external(webcam))
        #expect(HardwareChoice.camera(picked: webcam, connected: [webcam], builtInIsReady: false) == .external(webcam))
        #expect(HardwareChoice.camera(picked: webcam, connected: [], builtInIsReady: true) == .builtIn)
    }

    @Test func aWebcamIsRecognisedInAnotherPort() {
        var moved = webcam
        moved.id = "usb-2"
        #expect(webcam.find(in: [other, moved]) == moved)
        var twin = webcam
        twin.id = "usb-3"
        #expect(webcam.find(in: [moved, twin]) == nil, "two alike: do not guess")
        #expect(webcam.find(in: [moved, webcam, twin]) == webcam)
        #expect(monitor.find(in: [Hardware(id: "C", name: "Monitor")]) == nil, "displays need the same ID")
    }

    @Test func macBookScreenIsTheDefaultWhateverIsConnected() {
        #expect(HardwareChoice.display(picked: nil, connected: [monitor, second], lidIsOpen: true, cameraIsExternal: false) == .builtIn)
        #expect(HardwareChoice.display(picked: nil, connected: [monitor], lidIsOpen: true, cameraIsExternal: true) == .builtIn)
    }

    @Test func pickedDisplayIsUsedAndFallsBackWhenUnplugged() {
        #expect(HardwareChoice.display(picked: second, connected: [monitor, second], lidIsOpen: true, cameraIsExternal: false) == .external(second))
        #expect(HardwareChoice.display(picked: second, connected: [monitor], lidIsOpen: true, cameraIsExternal: false) == .builtIn)
    }

    @Test func closedLid() {
        #expect(HardwareChoice.display(picked: monitor, connected: [monitor], lidIsOpen: false, cameraIsExternal: false) == nil, "the camera is covered")
        #expect(HardwareChoice.display(picked: second, connected: [monitor, second], lidIsOpen: false, cameraIsExternal: true) == .external(second))
        #expect(HardwareChoice.display(picked: nil, connected: [monitor, second], lidIsOpen: false, cameraIsExternal: true) == .external(monitor))
        #expect(HardwareChoice.display(picked: nil, connected: [], lidIsOpen: false, cameraIsExternal: true) == nil)
    }

    /// Requests without a camera must keep working and mean the MacBook's own.
    @Test func scanRequestCarriesTheCamera() throws {
        let profile = FaceProfile(looks: [[1, 0]], revision: 7, eyes: EyeBaseline(left: 0.3, right: 0.3))
        let plain = ScanRequest(profile: profile, mode: .winkOrBlink, strictness: .high, timeout: 8)
        let with = ScanRequest(profile: profile, mode: .winkOrBlink, strictness: .high, timeout: 8, camera: webcam)
        let coder = JSONEncoder(), reader = JSONDecoder()
        #expect(try reader.decode(ScanRequest.self, from: coder.encode(plain)).camera == nil)
        #expect(try reader.decode(ScanRequest.self, from: coder.encode(with)).camera == webcam)
    }
}
