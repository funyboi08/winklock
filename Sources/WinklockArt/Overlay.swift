import AppKit
import QuartzCore
import WinklockCore

/// The black tile that hangs from the notch, or from the top edge of a display without one. On the lock screen it rests as a small face icon. A tap
/// starts face unlock, and the tile grows to show what is happening. It never takes keys or focus.
public final class Overlay {
    public enum State: Equatable {
        /// The face icon, waiting for a tap.
        case waiting
        case looking, recognised, unlocked
        case failed(String)
    }

    private struct Shape { var width, height, radius: CGFloat }
    private enum Form { case closed, resting, opened }

    /// Set to false for still poses that simply fade in and out.
    public var animates = true
    /// While true, the tile goes back to the face icon instead of disappearing.
    public var restsAsIcon = false
    public var onTap: () -> Void = {}
    /// Shown once the owner is recognised.
    public var hint = "Wink to unlock"
    /// The display that was picked, or nil for the MacBook's own.
    public var display: Hardware?
    /// With the MacBook's own camera there is nothing to show while the lid is closed.
    public var cameraIsExternal = false

    private var state: State?
    private var form = Form.closed
    private var window: NSPanel?
    private var button: TapButton?
    private var notch = Shape(width: 0, height: 0, radius: 0)
    private var tile = CAShapeLayer()
    private var content = CALayer()
    private var caption = CATextLayer()
    private var rings = FaceRings(radius: 0, scale: 2)
    private var icon = FaceIcon(size: 0, scale: 2)
    private var pendingWork: DispatchWorkItem?

    private let canvas = CGSize(width: 340, height: 230)
    /// Height of the part below the notch, when open and when resting.
    private let drop: CGFloat = 146
    private let rest: CGFloat = 46

    public init() {}

    /// Does nothing if there is no display to use, for example with the lid closed.
    public func show(_ next: State) {
        pendingWork?.cancel()
        if window == nil { open() }
        guard window != nil else { return }
        state = next
        move(to: next == .waiting ? .resting : .opened)
        button?.isListening = next == .waiting
        switch next {
        case .waiting:
            setCaption("")
            // The rings stop once they have faded out.
            after(animates ? 0.3 : 0) { [weak self] in self?.rings.set(.still, animated: false) }
        case .looking:
            rings.set(.spinning, animated: animates)
            setCaption("")
        case .recognised:
            rings.set(.spinning, animated: animates)
            setCaption(hint)
        case .unlocked:
            rings.set(.done, animated: animates)
            setCaption("")
            hide(after: 1.15)
        case .failed(let message):
            rings.set(.failed, animated: animates)
            setCaption(message)
            hide(after: 1.7)
        }
    }

    private var screen: NSScreen? { Displays.screen(picked: display, cameraIsExternal: cameraIsExternal) }

    public var displayIsAwake: Bool {
        Displays.number(picked: display, cameraIsExternal: cameraIsExternal).map { CGDisplayIsAsleep($0) == 0 } ?? false
    }

    /// Shows the face icon, on the right screen and above the lock screen, unless something else is showing.
    /// Returns false if there is no screen for it.
    @discardableResult
    public func offer() -> Bool {
        restsAsIcon = true
        guard state == nil || state == .waiting else { return true }
        if let window, window.frame != Self.frame(on: screen, canvas) { tearDown() }
        show(.waiting)
        if let window, let button {
            for panel in [window, button.panel] {
                panel.orderFrontRegardless()
                LockScreenSpace.shared?.add(panel)
            }
        }
        return window != nil
    }

    /// The face icon is not needed any more. A tick or message that is showing may finish.
    public func withdraw() {
        restsAsIcon = false
        if state == .waiting { hide() }
    }

    public func hide(after delay: TimeInterval = 0) {
        pendingWork?.cancel()
        after(delay) { [weak self] in
            guard let self else { return }
            self.restsAsIcon ? self.show(.waiting) : self.close()
        }
    }

    private func after(_ delay: TimeInterval, _ body: @escaping () -> Void) {
        let work = DispatchWorkItem(block: body)
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Window

    private static func frame(on screen: NSScreen?, _ size: CGSize) -> CGRect? {
        screen.map { CGRect(x: $0.frame.midX - size.width / 2, y: $0.frame.maxY - size.height, width: size.width, height: size.height) }
    }

    private func open() {
        guard let screen, let frame = Self.frame(on: screen, canvas) else { return }
        notch = Shape(width: 96, height: max(screen.safeAreaInsets.top, 1), radius: 8)
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            notch.width = screen.frame.width - l.width - r.width
        }

        let panel = Self.panel(frame)
        panel.ignoresMouseEvents = true
        let view = NSView(frame: CGRect(origin: .zero, size: canvas))
        view.wantsLayer = true
        build(in: view.layer!, scale: screen.backingScaleFactor)
        panel.contentView = view

        // The button is its own small window, so only the icon takes clicks.
        let resting = shape(.resting)
        let button = TapButton(frame: CGRect(x: frame.midX - resting.width / 2, y: frame.maxY - resting.height,
                                             width: resting.width, height: resting.height), panel: Self.panel)
        button.onTap = { [weak self] in
            guard let self, self.state == .waiting else { return }
            self.onTap()
        }
        for panel in [panel, button.panel] {
            panel.orderFrontRegardless()
            LockScreenSpace.shared?.add(panel)
        }
        window = panel
        self.button = button
        if !animates { fade(view.layer!, from: 0, to: 1, duration: 0.2) }
    }

    private static func panel(_ frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return panel
    }

    private func build(in root: CALayer, scale: CGFloat) {
        form = .closed
        tile = CAShapeLayer()
        tile.path = outline(shape(.closed))
        tile.fillColor = .black
        tile.contentsScale = scale
        root.addSublayer(tile)

        icon = FaceIcon(size: 27, scale: scale)
        icon.position = CGPoint(x: canvas.width / 2, y: canvas.height - notch.height - rest / 2 + 2)
        icon.opacity = 0
        root.addSublayer(icon)

        content = CALayer()
        content.frame = CGRect(x: 0, y: canvas.height - notch.height - drop, width: canvas.width, height: drop)
        content.opacity = 0
        root.addSublayer(content)

        rings = FaceRings(radius: 40, scale: scale)
        rings.position = CGPoint(x: canvas.width / 2, y: restingHeight(withCaption: false))
        content.addSublayer(rings)

        caption = CATextLayer()
        caption.frame = CGRect(x: 0, y: 15, width: canvas.width, height: 17)
        caption.alignmentMode = .center
        caption.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        caption.fontSize = 12
        caption.foregroundColor = NSColor(white: 1, alpha: 0.85).cgColor
        caption.contentsScale = scale
        caption.opacity = 0
        caption.actions = ["contents": NSNull()] // New words replace the old ones at once.
        content.addSublayer(caption)
    }

    // MARK: - Movement

    private func shape(_ form: Form) -> Shape {
        switch form {
        case .closed: return notch
        case .resting: return Shape(width: notch.width, height: notch.height + rest, radius: 22)
        case .opened: return Shape(width: max(notch.width + 6, 180), height: notch.height + drop, radius: 46)
        }
    }

    private func move(to next: Form) {
        guard next != form else { return }
        let old = form, from = tile.presentation()?.path ?? tile.path, now = CACurrentMediaTime()
        form = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        tile.path = outline(shape(next))
        let iconWas = icon.presentation()?.opacity ?? icon.opacity, contentWas = content.presentation()?.opacity ?? content.opacity
        icon.opacity = next == .resting ? 1 : 0
        content.opacity = next == .opened ? 1 : 0
        guard animates else { return }

        // Straight from the notch, it first takes a breath: a little wider, then back. Then it drops.
        let breath = old == .closed && next == .opened ? 0.20 : 0
        if breath > 0 {
            let stretch = CAKeyframeAnimation(keyPath: "path")
            stretch.values = [outline(notch), outline(Shape(width: notch.width + 40, height: notch.height + 1, radius: notch.radius + 3)), outline(notch)]
            stretch.keyTimes = [0, 0.55, 1]
            stretch.duration = breath
            stretch.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
            tile.add(stretch, forKey: "stretch")
        }
        if next == .closed || (old == .opened && next == .resting) {
            let lift = CABasicAnimation(keyPath: "path")
            lift.fromValue = from
            lift.duration = 0.30
            lift.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.3, 1)
            tile.add(lift, forKey: "move")
        } else {
            let fall = CASpringAnimation(keyPath: "path")
            fall.fromValue = from
            fall.damping = 18
            fall.stiffness = 230
            fall.mass = 0.9
            fall.duration = fall.settlingDuration
            fall.beginTime = now + breath
            fall.fillMode = .backwards
            // Added below the stretch, which covers the first moment.
            let stretch = tile.animation(forKey: "stretch")
            tile.removeAnimation(forKey: "stretch")
            tile.add(fall, forKey: "move")
            if let stretch { tile.add(stretch, forKey: "stretch") }
        }

        if icon.opacity != iconWas { fade(icon, from: iconWas, to: icon.opacity, duration: next == .resting ? 0.25 : 0.12, delay: next == .resting ? 0.10 : 0) }
        if content.opacity != contentWas {
            let appears = next == .opened
            fade(content, from: contentWas, to: content.opacity, duration: appears ? 0.25 : 0.14, delay: appears ? breath + 0.08 : 0)
            if appears { grow(rings, from: 0.55, delay: breath + 0.05) }
        }
        if next == .resting { grow(icon, from: 0.6, delay: 0.08) }
    }

    private func grow(_ layer: CALayer, from scale: CGFloat, delay: Double) {
        let a = CASpringAnimation(keyPath: "transform.scale")
        a.fromValue = scale
        a.damping = 15
        a.stiffness = 170
        a.duration = a.settlingDuration
        a.beginTime = CACurrentMediaTime() + delay
        a.fillMode = .backwards
        layer.add(a, forKey: "grow")
    }

    /// Straight across the top with small flares, like the real notch, and rounded at the bottom.
    /// Every outline has the same points, so one can turn smoothly into another.
    private func outline(_ s: Shape) -> CGPath {
        let left = (canvas.width - s.width) / 2, right = left + s.width, top = canvas.height, bottom = top - s.height
        let r = min(s.radius, s.height / 2, s.width / 2), flare = min(6, s.height / 2)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: left - flare, y: top))
        p.addQuadCurve(to: CGPoint(x: left, y: top - flare), control: CGPoint(x: left, y: top))
        p.addLine(to: CGPoint(x: left, y: bottom + r))
        p.addCurve(to: CGPoint(x: left + r, y: bottom), control1: CGPoint(x: left, y: bottom + 0.42 * r), control2: CGPoint(x: left + 0.42 * r, y: bottom))
        p.addLine(to: CGPoint(x: right - r, y: bottom))
        p.addCurve(to: CGPoint(x: right, y: bottom + r), control1: CGPoint(x: right - 0.42 * r, y: bottom), control2: CGPoint(x: right, y: bottom + 0.42 * r))
        p.addLine(to: CGPoint(x: right, y: top - flare))
        p.addQuadCurve(to: CGPoint(x: right + flare, y: top), control: CGPoint(x: right, y: top))
        p.closeSubpath()
        return p
    }

    private func restingHeight(withCaption: Bool) -> CGFloat { withCaption ? 87 : 74 }

    /// The rings move up a little to make room for words.
    private func setCaption(_ text: String) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animates)
        CATransaction.setAnimationDuration(0.25)
        caption.opacity = text.isEmpty ? 0 : 1
        rings.position.y = restingHeight(withCaption: !text.isEmpty)
        CATransaction.commit()
        guard !text.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        caption.string = text
        CATransaction.commit()
    }

    /// Back up into the notch, then gone.
    private func close() {
        guard window != nil else { return }
        state = nil
        button?.isListening = false
        move(to: .closed)
        if !animates, let root = window?.contentView?.layer {
            root.opacity = 0
            fade(root, from: 1, to: 0, duration: 0.2)
        }
        after(animates ? 0.32 : 0.22) { [weak self] in self?.tearDown() }
    }

    private func tearDown() {
        rings.set(.still, animated: false)
        button?.isListening = false
        for panel in [window, button?.panel] {
            panel?.orderOut(nil)
            panel?.contentView = nil
            panel?.close()
        }
        window = nil
        button = nil
        state = nil
    }

    private func fade(_ layer: CALayer, from: Float, to: Float, duration: Double, delay: Double = 0) {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.beginTime = CACurrentMediaTime() + delay
        a.fillMode = .backwards
        layer.add(a, forKey: "fade")
    }
}

/// An invisible button over the face icon.
///
/// It is not documented whether macOS passes clicks to other apps on the lock screen. So besides normal
/// clicks, this also notices when the mouse button goes down while the pointer is on the icon.
private final class TapButton {
    let panel: NSPanel
    var onTap: () -> Void = {}
    private var timer: Timer?
    private var clicks: UInt32 = 0

    init(frame: CGRect, panel make: (CGRect) -> NSPanel) {
        panel = make(frame)
        // Explicitly set, so clicks count although nothing visible is drawn here.
        panel.ignoresMouseEvents = false
        let view = ClickView(frame: CGRect(origin: .zero, size: frame.size))
        view.onClick = { [weak self] in self?.onTap() }
        panel.contentView = view
    }

    var isListening = false {
        didSet {
            panel.ignoresMouseEvents = !isListening
            guard isListening != oldValue else { return }
            timer?.invalidate()
            timer = nil
            guard isListening else { return }
            clicks = Self.clickCount
            let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in self?.check() }
            timer.tolerance = 0.05
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private static var clickCount: UInt32 { CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown) }

    private func check() {
        let now = Self.clickCount
        guard now != clicks else { return }
        clicks = now
        if panel.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) { onTap() }
    }

    private final class ClickView: NSView {
        var onClick: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onClick() }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityLabel() -> String? { "Unlock with your face" }
        override func accessibilityPerformPress() -> Bool { onClick(); return true }
    }
}

/// Lets the overlay appear above the lock screen.
///
/// Normal windows are hidden while the Mac is locked. macOS draws its own lock screen notifications in
/// a "space" at a higher level, and this uses the same private SkyLight calls. If any of them is
/// missing, unlocking still works and only the animation is lost.
final class LockScreenSpace {
    static let shared = LockScreenSpace()

    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let addWindows: AddWindows

    private init?() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW) else { return nil }
        func load<T>(_ name: String, _: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: T.self) } }
        guard let main = load("SLSMainConnectionID", Connection.self),
              let create = load("SLSSpaceCreate", Create.self),
              let setLevel = load("SLSSpaceSetAbsoluteLevel", SetLevel.self),
              let show = load("SLSShowSpaces", Show.self),
              let add = load("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self) else { return nil }
        connection = main()
        space = create(connection, 1, 0)
        guard space != 0 else { return nil }
        _ = setLevel(connection, space, 400)
        _ = show(connection, [NSNumber(value: space)] as CFArray)
        addWindows = add
    }

    func add(_ window: NSWindow) {
        _ = addWindows(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
    }
}
