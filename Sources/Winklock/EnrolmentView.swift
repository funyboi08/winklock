import AVFoundation
import SwiftUI
import WinklockCore

/// Face registration: a round camera picture inside a ring of marks that turn green as you move your head.
struct EnrolmentView: View {
    @ObservedObject var model: EnrolmentModel
    @ObservedObject var settings: SettingsModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if showsCamera {
                    CameraPreview(session: model.camera.session)
                        .frame(width: 2 * Dial.radius, height: 2 * Dial.radius)
                        .clipShape(Circle())
                }
                Dial(model: model)
            }
            .frame(width: 330, height: 330)
            .accessibilityElement()
            .accessibilityLabel("Face registration")
            .accessibilityValue("\(model.enrolment.marks.filter { $0 }.count * 100 / Enrolment.markCount) percent of the circle done")

            VStack(spacing: 8) {
                Text(title).font(.title2.bold()).foregroundStyle(.white)
                Text(detail).font(.body).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                if model.phase == .intro, !settings.cameras.isEmpty || settings.configuration.camera != nil || !settings.lidIsOpen {
                    HardwarePicker(title: "Camera", own: "MacBook camera", connected: settings.cameras, picked: settings.pickedCamera).fixedSize()
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: 330, height: 112, alignment: .top)

            buttons.frame(height: 76, alignment: .top)
        }
        .padding(.top, 26)
        .frame(maxWidth: .infinity)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    private var showsCamera: Bool { [.scanning, .circleDone, .eyes].contains(model.phase) }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 12) {
            switch model.phase {
            case .intro:
                wide("Get Started", model.start)
                cancel
            case .scanning, .circleDone, .eyes:
                if model.offersSkip { Button("Continue Without This Step", action: model.skip).buttonStyle(.link) }
                cancel
            case .saved: wide("Done", close)
            case .failed: wide("Close", close)
            }
        }
    }

    private var cancel: some View {
        Button("Cancel", action: close).buttonStyle(.link).keyboardShortcut(.cancelAction)
    }

    private func wide(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(width: 250) }
            .buttonStyle(.borderedProminent).tint(.blue).controlSize(.large).keyboardShortcut(.defaultAction)
    }

    private var title: String {
        switch model.phase {
        case .intro: return "Register Your Face"
        case .circleDone: return "Face Scan Complete"
        case .saved: return "Your Face Is Registered"
        case .failed: return model.enrolment.step == .done ? "Your Face Could Not Be Saved" : "The Camera Did Not Start"
        case .scanning, .eyes: break
        }
        switch model.enrolment.step {
        case .straight: return "Place Your Face in the Circle"
        case .left: return "Turn Your Head to the Left"
        case .right: return "Now Turn to the Right"
        case .circle: return "Move Your Head Slowly to Complete the Circle"
        case .eyes, .done: return "Wink or Blink Twice"
        }
    }

    private var detail: String {
        switch model.phase {
        case .intro: return "Turn left, turn right, then move your head all the way round. At the end, wink or blink."
        case .circleDone: return "One last step for your eyes."
        case .saved: return "Winklock will now know it's you."
        case .failed:
            return model.enrolment.step == .done ? "macOS did not let Winklock save to your Keychain. Please try again."
                : "Open the lid or pick a connected webcam, close other apps that use the camera, then try again."
        case .scanning, .eyes: break
        }
        switch model.enrolment.hint {
        case .noFace: return "I can't see a face yet."
        case .oneFaceOnly: return "Only one person in view, please."
        case .comeCloser: return "Come a little closer."
        case .moreLight: return "A bit more light on your face would help."
        case .holdStill: return "Move a little more slowly."
        case .lookStraight: return "Look straight at the camera."
        case .none: break
        }
        switch model.enrolment.step {
        case .straight: return "Look straight at the camera."
        case .left, .right: return "Keep your eyes on the screen."
        case .circle: return model.enrolment.shouldLookUp ? "Lift your chin and roll over the top." : "Lower your chin and roll round the bottom."
        case .eyes, .done:
            return model.enrolment.closuresSeen == 0 ? "Look straight ahead. Close firmly, then open." : "Good. Once more."
        }
    }
}

/// Everything drawn on and around the camera picture. All movement comes from the times in the model.
private struct Dial: View {
    static let radius: CGFloat = 118
    @ObservedObject var model: EnrolmentModel

    private static let green = Color(red: 0.20, green: 0.80, blue: 0.36)
    private static let cyan = Color(red: 0.55, green: 0.97, blue: 0.95)

    var body: some View {
        TimelineView(.animation(paused: model.phase == .failed)) { time in
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                draw(&context, now: time.date)
            }
        }
        .allowsHitTesting(false)
    }

    private func draw(_ c: inout GraphicsContext, now: Date) {
        let t = now.timeIntervalSince(model.phaseBegan)
        switch model.phase {
        case .intro:
            marks(c, now: now) { angle in 0.5 + 0.5 * cos(angle - t * 1.5) }
            face(c, t)
        case .scanning:
            if model.enrolment.step.rawValue >= Enrolment.Step.left.rawValue, model.enrolment.step != .eyes { guides(c) }
            marks(c, now: now, wave: wave(now))
        case .circleDone:
            let p = ease(t / 0.45)
            marks(c, now: now, shrink: p)
            c.fill(circle(Self.radius), with: .color(.black.opacity(0.45 * p)))
            ring(c, opacity: p)
            tick(c, size: 46, progress: ease((t - 0.35) / 0.35))
        case .eyes:
            c.fill(circle(Self.radius), with: .color(.black.opacity(0.45 * (1 - ease(t / 0.4)))))
            halves(c, now: now, fadeIn: ease(t / 0.4))
            eyes(c, t)
        case .saved:
            c.stroke(arc(52, from: 0, to: 360 * ease(t / 0.5)), with: .color(Self.green), style: .init(lineWidth: 5, lineCap: .round))
            tick(c, size: 52, progress: ease((t - 0.4) / 0.35))
        case .failed: break
        }
    }

    // MARK: - The ring of marks

    /// Grey marks grow and turn green once your head has pointed at them.
    private func marks(_ c: GraphicsContext, now: Date, shrink: Double = 0, wave: ((Double) -> Double)? = nil) {
        guard shrink < 1 else { return }
        for i in 0..<Enrolment.markCount {
            let angle = 2 * Double.pi * Double(i) / Double(Enrolment.markCount)
            let lit = model.litAt[i].map { pop(now.timeIntervalSince($0) / 0.35) } ?? 0
            let glow = lit > 0 ? 0 : pow(wave?(angle) ?? 0, 5)
            let length = (11 + 13 * lit + 11 * glow) * (1 - shrink)
            let inner = Double(Self.radius) + 10
            var p = Path()
            p.move(to: CGPoint(x: sin(angle) * inner, y: -cos(angle) * inner))
            p.addLine(to: CGPoint(x: sin(angle) * (inner + length), y: -cos(angle) * (inner + length)))
            let color = lit > 0 ? Self.green : Color.white.opacity(0.42 + 0.45 * glow)
            c.stroke(p, with: .color(color), style: .init(lineWidth: 3, lineCap: .round))
        }
    }

    /// A ripple on the side you should turn to next.
    private func wave(_ now: Date) -> ((Double) -> Double)? {
        let beat = 0.55 + 0.45 * sin(now.timeIntervalSinceReferenceDate * 4)
        let centre: Double
        switch model.enrolment.step {
        case .left: centre = 1.5 * .pi
        case .right: centre = 0.5 * .pi
        case .circle: centre = model.enrolment.shouldLookUp ? 0 : .pi
        case .straight, .eyes, .done: return nil
        }
        return { max(0, cos($0 - centre)) * beat }
    }

    private func ring(_ c: GraphicsContext, opacity: Double) {
        c.stroke(circle(Self.radius + 6), with: .color(Self.green.opacity(opacity)), lineWidth: 4.5)
    }

    /// For the eyes, the ring becomes two halves, one for each wink or blink.
    private func halves(_ c: GraphicsContext, now: Date, fadeIn: Double) {
        if fadeIn < 1 { ring(c, opacity: 1 - fadeIn) }
        for (i, start) in [184.0, 4.0].enumerated() {
            let style = StrokeStyle(lineWidth: 4.5, lineCap: .round)
            c.stroke(arc(Self.radius + 6, from: start, to: start + 172), with: .color(.white.opacity(0.28 * fadeIn)), style: style)
            guard let done = model.closedAt[i] else { continue }
            let p = ease(now.timeIntervalSince(done) / 0.35)
            c.stroke(arc(Self.radius + 6, from: start, to: start + 172 * p), with: .color(Self.green), style: style)
        }
    }

    // MARK: - Guide lines

    /// Two curved lines, as if drawn on a globe, that turn with your head.
    private func guides(_ c: GraphicsContext) {
        var c = c
        let r = Double(Self.radius)
        c.clip(to: circle(Self.radius))
        c.blendMode = .plusLighter
        let x = max(-1.5, min(1.5, Double(model.direction.x))) * 0.58, y = max(-1.5, min(1.5, Double(model.direction.y))) * 0.58
        for k in 0..<15 {
            let back = Double(k) / 15, strength = pow(1 - back, 1.1)
            // Later lines trail towards the middle, which gives the woven look.
            var across = Path(), down = Path()
            for s in 0...40 {
                let a = Double.pi * (Double(s) / 40 - 0.5)
                let bend = 1 - 0.62 * back
                let flat = CGPoint(x: r * sin(a), y: -r * y * bend * cos(a) + (abs(y) < 0.05 ? Double(k) * 0.9 : 0))
                let tall = CGPoint(x: r * x * bend * cos(a) + (abs(x) < 0.05 ? Double(k) * 0.9 : 0), y: r * sin(a))
                s == 0 ? across.move(to: flat) : across.addLine(to: flat)
                s == 0 ? down.move(to: tall) : down.addLine(to: tall)
            }
            c.stroke(across, with: .color(Self.cyan.opacity((k == 0 ? 0.80 : 0.50) * strength)), lineWidth: k == 0 ? 2.4 : 1.5)
            c.stroke(down, with: .color(Self.cyan.opacity((k == 0 ? 0.70 : 0.22) * strength)), lineWidth: k == 0 ? 2.4 : 1.3)
        }
    }

    // MARK: - Small drawings

    /// The intro: a simple face that shows the movement by looking slowly around.
    private func face(_ c: GraphicsContext, _ t: Double) {
        let look = CGPoint(x: sin(t * 1.5) * 13, y: -cos(t * 1.5) * 11)
        let line = StrokeStyle(lineWidth: 5, lineCap: .round), white = GraphicsContext.Shading.color(.white.opacity(0.9))
        c.stroke(circle(50), with: white, style: line)
        // The face winks once per turn.
        let wink = (t * 1.5).truncatingRemainder(dividingBy: 2 * .pi) < 0.5
        for (i, x) in [-15.0, 15.0].enumerated() {
            var eye = Path()
            if wink, i == 1 {
                eye.move(to: CGPoint(x: x - 6 + look.x, y: -10 + look.y))
                eye.addQuadCurve(to: CGPoint(x: x + 6 + look.x, y: -10 + look.y), control: CGPoint(x: x + look.x, y: -17 + look.y))
            } else {
                eye.move(to: CGPoint(x: x + look.x, y: -16 + look.y))
                eye.addLine(to: CGPoint(x: x + look.x, y: -7 + look.y))
            }
            c.stroke(eye, with: white, style: line)
        }
        var smile = Path()
        smile.move(to: CGPoint(x: -14 + look.x, y: 13 + look.y))
        smile.addQuadCurve(to: CGPoint(x: 14 + look.x, y: 13 + look.y), control: CGPoint(x: look.x, y: 27 + look.y))
        c.stroke(smile, with: white, style: line)
    }

    /// The eye step: two eyes at the bottom of the picture that show a wink, then a blink.
    private func eyes(_ c: GraphicsContext, _ t: Double) {
        var badge = Path()
        badge.addRoundedRect(in: CGRect(x: -38, y: 74, width: 76, height: 32), cornerSize: CGSize(width: 16, height: 16))
        c.fill(badge, with: .color(.black.opacity(0.6)))
        let beat = t.truncatingRemainder(dividingBy: 3.2)
        let shutRight = (0.9...1.25).contains(beat) || (2.5...2.8).contains(beat), shutLeft = (2.5...2.8).contains(beat)
        for (x, shut) in [(-14.0, shutLeft), (14.0, shutRight)] {
            var eye = Path()
            if shut {
                eye.move(to: CGPoint(x: x - 7, y: 91))
                eye.addQuadCurve(to: CGPoint(x: x + 7, y: 91), control: CGPoint(x: x, y: 85))
                c.stroke(eye, with: .color(Self.green), style: .init(lineWidth: 3.5, lineCap: .round))
            } else {
                eye.addEllipse(in: CGRect(x: x - 4, y: 83, width: 8, height: 14))
                c.fill(eye, with: .color(.white))
            }
        }
    }

    private func tick(_ c: GraphicsContext, size r: Double, progress: Double) {
        guard progress > 0 else { return }
        var p = Path()
        p.move(to: CGPoint(x: -0.40 * r, y: 0.02 * r))
        p.addLine(to: CGPoint(x: -0.10 * r, y: 0.34 * r))
        p.addLine(to: CGPoint(x: 0.42 * r, y: -0.34 * r))
        c.stroke(p.trimmedPath(from: 0, to: progress), with: .color(Self.green), style: .init(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
    }

    private func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)) }

    /// Degrees clockwise from the top.
    private func arc(_ r: CGFloat, from: Double, to: Double) -> Path {
        Path { $0.addArc(center: .zero, radius: r, startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: false) }
    }

    private func ease(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        return 1 - pow(1 - x, 3)
    }

    /// Grows a little too far, then settles.
    private func pop(_ x: Double) -> Double {
        let x = min(max(x, 0), 1) - 1
        return 1 + 2.7 * x * x * x + 1.7 * x * x
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView(), layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        // Mirrored, so it behaves like a mirror. Only the preview, not the frames that are analysed.
        guard let connection = (view.layer as? AVCaptureVideoPreviewLayer)?.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
    }
}
