import AVFoundation
import WinklockCore

/// The Mac's own camera, or the external one that was picked in the settings.
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Failure: Error { case notAllowed, notFound, cannotOpen }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "winklock.camera", qos: .userInteractive)
    private let picked: Hardware?
    private let onFrame: (CVPixelBuffer, TimeInterval) -> Void

    /// `onFrame` runs on a background queue, one frame at a time. Late frames are dropped.
    init(_ picked: Hardware?, onFrame: @escaping (CVPixelBuffer, TimeInterval) -> Void) {
        self.picked = picked
        self.onFrame = onFrame
    }

    private static func devices(_ type: AVCaptureDevice.DeviceType, _ transports: Set<String>) -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [type], mediaType: .video, position: .unspecified).devices.filter { device in
            let code = UInt32(bitPattern: device.transportType)
            return transports.contains(String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self))
        }
    }

    private static var builtIn: AVCaptureDevice? { devices(.builtInWideAngleCamera, ["bltn"]).first }

    /// Real cameras on a cable. Virtual ones are left out, because any app could use one to play a
    /// recording of the owner.
    private static var externalDevices: [AVCaptureDevice] { devices(.external, ["usb ", "thun", "pci ", "1394"]) }

    private static func hardware(_ device: AVCaptureDevice) -> Hardware {
        Hardware(id: device.uniqueID, name: device.localizedName, model: device.modelID)
    }

    /// The external cameras that are plugged in now.
    static var external: [Hardware] { externalDevices.map(hardware) }

    /// macOS suspends the built-in camera while the lid is closed.
    static func device(for picked: Hardware?) -> AVCaptureDevice? {
        let own = builtIn
        guard let picked else { return own }
        let others = externalDevices
        switch HardwareChoice.camera(picked: picked, connected: others.map(hardware), builtInIsReady: own.map { !$0.isSuspended } ?? false) {
        case .builtIn: return own
        case .external(let camera): return others.first { $0.uniqueID == camera.id }
        case nil: return nil
        }
    }

    func start() throws {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { throw Failure.notAllowed }
        guard let device = Self.device(for: picked) else { throw Failure.notFound }
        guard let input = try? AVCaptureDeviceInput(device: device) else { throw Failure.cannotOpen }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        // Plenty for one face at arm's length, and far cheaper than full resolution.
        session.sessionPreset = [.vga640x480, .medium, .high].first(where: device.supportsSessionPreset) ?? .high
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw Failure.cannotOpen
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        queue.async { [session] in session.startRunning() }
    }

    func stop() {
        queue.async { [session] in session.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        autoreleasepool { onFrame(buffer, CMSampleBufferGetPresentationTimeStamp(sample).seconds) }
    }
}
