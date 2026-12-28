import AppKit

@MainActor
protocol VideoPanelDelegate: AnyObject {
    func videoMouse(_ type: CGEventType, at place: CGPoint)
    func videoKey(_ event: NSEvent)
    func videoLateKey(_ event: NSEvent)
    func videoLeft()
    func videoReturned()
    func videoClosed()
}

final class VideoPanel: NSPanel {
    static let cornerRadius: CGFloat = 10
    var adjusted = false
    fileprivate(set) var ratio: CGFloat
    var isBlank: Bool { notice.isHidden && picture.contents == nil }
    let picture = CALayer()
    private let notice = NSTextField(labelWithString: L("video.loading"))

    init(actions: VideoPanelDelegate, frame: CGRect) {
        ratio = frame.height / frame.width
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        let view = VideoView(actions: actions, picture: picture)
        contentView = view
        notice.textColor = .white
        notice.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(notice)
        NSLayoutConstraint.activate([
            notice.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        if let saved = Settings.floatFrame,
           let place = FloatShape.restored(saved, ratio: ratio, screens: NSScreen.screens.map(\.visibleFrame)) {
            setFrame(place, display: false)
            adjusted = true
        }
        setVisible(false)
    }

    override var canBecomeKey: Bool { true }

    override func becomeKey() {
        super.becomeKey()
        contentView?.layer?.borderWidth = 2
    }

    override func resignKey() {
        super.resignKey()
        contentView?.layer?.borderWidth = 0
    }

    func releaseKeyboard() {
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }

    func setVisible(_ on: Bool) {
        alphaValue = on ? 1 : 0
        ignoresMouseEvents = !on
        if on { orderFrontRegardless() } else if isKeyWindow { orderOut(nil) }
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = nil
        CATransaction.commit()
    }

    func fit(_ size: CGSize) {
        ratio = size.height / size.width
        guard (contentView as? VideoView)?.isPressed == false,
              let place = FloatShape.fitted(frame, ratio: ratio, top: screen?.visibleFrame.maxY) else { return }
        setFrame(place, display: true)
    }

    func show(_ surface: IOSurface, crop: CGRect) {
        notice.isHidden = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = surface
        picture.contentsRect = CGRect(x: crop.minX, y: 1 - crop.maxY, width: crop.width, height: crop.height)
        CATransaction.commit()
    }
}

final class VideoView: NSView {
    private static let nudge: CGFloat = 4
    private static let keys: Set<UInt16> = [38, 40, 37, 46, 49, 123, 124]
    private weak var actions: VideoPanelDelegate?
    private let picture: CALayer
    private var look = ControlLook.current
    private var buttons: ControlPlate?
    private var grip: ControlPlate?
    private var gripGlyph: ControlGlyph?
    private var press: (event: NSEvent, mouse: CGPoint, frame: CGRect, part: FloatShape.Part)?
    private let drag = WindowDrag()
    private var resizing: CADisplayLink?
    private var moved = false
    var isPressed: Bool { press != nil || drag.isActive }

    init(actions: VideoPanelDelegate, picture: CALayer) {
        self.actions = actions
        self.picture = picture
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = VideoPanel.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderColor = NSColor.keyboardFocusIndicatorColor.cgColor
        picture.contentsGravity = .resizeAspect
        layer?.addSublayer(picture)
        buildControls()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = bounds
        CATransaction.commit()
    }

    @objc private func close() { actions?.videoClosed() }
    @objc private func comeBack() { actions?.videoReturned() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit == nil || (hit is NSButton && buttons?.isShown == true) ? hit : self
    }
    override func mouseEntered(with event: NSEvent) {
        showControls(true)
        let point = convert(event.locationInWindow, from: nil)
        send(.leftMouseDragged, at: CGPoint(x: point.x + (point.x < bounds.midX ? Self.nudge : -Self.nudge), y: point.y))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, let window, !isPressed else { return }
            let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if bounds.contains(point) { send(.leftMouseDragged, at: point) }
        }
    }

    override func mouseMoved(with event: NSEvent) {
        gripGlyph?.isHovered = FloatShape.part(at: event.locationInWindow, in: bounds.size) == .corner
        send(.leftMouseDragged, event)
    }

    override func mouseExited(with event: NSEvent) { if !isPressed { leave() } }

    override func keyDown(with event: NSEvent) { type(event) }
    override func keyUp(with event: NSEvent) { type(event) }

    private func type(_ event: NSEvent) {
        if !isPressed, isOutside {
            actions?.videoLateKey(event)
            leave()
        } else if Self.keys.contains(event.keyCode) {
            actions?.videoKey(event)
        }
    }

    private var isOutside: Bool {
        guard let window else { return true }
        return !bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func leave() {
        showControls(false)
        actions?.videoLeft()
    }

    private func showControls(_ on: Bool) {
        if on, look != .current { buildControls() }
        for plate in [buttons, grip] { plate?.show(on) }
        if !on { gripGlyph?.isHovered = false }
    }

    private func buildControls() {
        look = .current
        for plate in [buttons, grip] { plate?.removeFromSuperview() }
        let pair = ControlPlate([
            ControlButton("VideoUnpin", "mirror.unpin", look: look, target: self, action: #selector(close)),
            ControlButton("VideoReturn", "video.return", look: look, target: self, action: #selector(comeBack))
        ], size: CGSize(width: ControlButton.size.width * 2, height: ControlButton.size.height), look: look)
        pair.attach(to: self, top: 8)
        let glyph = ControlGlyph("VideoGrip", inset: CGSize(width: 2.5, height: 2.5), look: look)
        let corner = ControlPlate([glyph], size: CGSize(width: 30, height: 30), look: look)
        corner.toolTip = L("video.resize")
        corner.attach(to: self, top: 10)
        NSLayoutConstraint.activate([
            pair.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            corner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        ])
        buttons = pair
        grip = corner
        gripGlyph = glyph
    }

    private func send(_ type: CGEventType, _ event: NSEvent) {
        send(type, at: convert(event.locationInWindow, from: nil))
    }

    private func send(_ type: CGEventType, at point: CGPoint) {
        actions?.videoMouse(type, at: FloatShape.place(of: point, in: bounds.size))
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, !drag.isActive else { return }
        let part = FloatShape.part(at: event.locationInWindow, in: bounds.size)
        press = (event, window.convertPoint(toScreen: event.locationInWindow), window.frame, part)
        moved = false
        gripGlyph?.isPressed = part == .corner
        window.makeKey()
        if part == .controls { send(.leftMouseDown, event) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window = window as? VideoPanel, let press else { return }
        if press.part == .controls { return send(.leftMouseDragged, event) }
        let mouse = window.convertPoint(toScreen: event.locationInWindow)
        let move = CGPoint(x: mouse.x - press.mouse.x, y: mouse.y - press.mouse.y)
        guard moved || hypot(move.x, move.y) > 4 else { return }
        moved = true
        window.adjusted = true
        guard press.part == .corner else {
            self.press = nil
            return drag.begin(window, with: press.event) { [weak self] _ in self?.leaveIfOutside() }
        }
        guard resizing == nil else { return }
        resizing = displayLink(target: self, selector: #selector(applyFrame))
        resizing?.add(to: .main, forMode: .common)
    }

    @objc private func applyFrame() {
        guard let window = window as? VideoPanel, let press else { return }
        let mouse = NSEvent.mouseLocation, largest = window.screen?.visibleFrame.width ?? .greatestFiniteMagnitude
        let move = CGPoint(x: mouse.x - press.mouse.x, y: mouse.y - press.mouse.y)
        let frame = FloatShape.resized(press.frame, by: move, ratio: window.ratio, largest: largest)
        if frame != window.frame { window.setFrame(frame, display: false) }
    }

    private func finishResizing() {
        guard resizing != nil else { return }
        applyFrame()
        resizing?.invalidate()
        resizing = nil
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        finishResizing()
        self.press = nil
        gripGlyph?.isPressed = false
        if press.part == .picture, !moved { send(.leftMouseDown, event) }
        if press.part == .controls || (press.part == .picture && !moved) { send(.leftMouseUp, event) }
        leaveIfOutside()
    }

    private func leaveIfOutside() {
        if isOutside { leave() }
    }

    override func scrollWheel(with event: NSEvent) {}
}
