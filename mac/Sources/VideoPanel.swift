import AppKit

@MainActor
protocol VideoPanelDelegate: AnyObject {
    func videoMouse(_ type: CGEventType, at place: CGPoint)
    func videoKey(_ event: NSEvent)
    func videoReturned()
    func videoClosed()
}

final class VideoPanel: NSPanel {
    static let cornerRadius: CGFloat = 10
    var adjusted = false
    fileprivate(set) var ratio: CGFloat
    private let picture = CALayer()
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
        let height = (frame.width * ratio).rounded()
        guard abs(frame.height - height) > 1, (contentView as? VideoView)?.isPressed == false else { return }
        var place = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height)
        if let top = screen?.visibleFrame.maxY, frame.maxY <= top { place.origin.y = min(place.minY, top - height) }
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
    private static let smallestWidth: CGFloat = 200
    private static let gripSize: CGFloat = 24
    private static let controlsHeight: CGFloat = 0.16
    private static let keys: Set<UInt16> = [38, 40, 37, 46, 49, 123, 124]
    private weak var actions: VideoPanelDelegate?
    private let picture: CALayer
    private lazy var buttons = GlassBar.make([
        GlassButton("Unpin", "mirror.unpin", size: CGSize(width: 36, height: 32), target: self, action: #selector(close)),
        GlassButton("Return", "video.return", size: CGSize(width: 36, height: 32), target: self, action: #selector(comeBack))
    ], height: 32)
    private let grip = GlassBar.grip(size: gripSize)
    private var press: (mouse: CGPoint, frame: CGRect, part: Part)?
    private var moved = false
    var isPressed: Bool { press != nil }
    private enum Part { case picture, controls, corner }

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
        for control in [buttons, grip] {
            control.isHidden = true
            addSubview(control)
        }
        NSLayoutConstraint.activate([
            buttons.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            grip.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            grip.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        ])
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
        return hit is NSButton || hit == nil ? hit : self
    }
    override func mouseEntered(with event: NSEvent) {
        showControls(true)
        send(.leftMouseDragged, event)
    }

    override func mouseMoved(with event: NSEvent) { send(.leftMouseDragged, event) }

    override func mouseExited(with event: NSEvent) { if press == nil { leave() } }

    override func keyDown(with event: NSEvent) { if Self.keys.contains(event.keyCode) { actions?.videoKey(event) } }
    override func keyUp(with event: NSEvent) { if Self.keys.contains(event.keyCode) { actions?.videoKey(event) } }

    private func leave() {
        showControls(false)
        (window as? VideoPanel)?.releaseKeyboard()
    }

    private func showControls(_ on: Bool) {
        for control in [buttons, grip] { if on { GlassBar.reveal(control) } else { control.isHidden = true } }
    }

    private func send(_ type: CGEventType, _ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        actions?.videoMouse(type, at: CGPoint(x: min(1, max(0, point.x / bounds.width)), y: min(1, max(0, 1 - point.y / bounds.height))))
    }

    private func part(at point: CGPoint) -> Part {
        let reach = Self.gripSize + 12
        if point.x > bounds.maxX - reach, point.y > bounds.maxY - reach { return .corner }
        return point.y < bounds.height * Self.controlsHeight ? .controls : .picture
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let part = part(at: event.locationInWindow)
        press = (window.convertPoint(toScreen: event.locationInWindow), window.frame, part)
        moved = false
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
            return window.setFrameOrigin(CGPoint(x: press.frame.minX + move.x, y: press.frame.minY + move.y))
        }
        let ratio = window.ratio
        let largest = window.screen?.visibleFrame.width ?? .greatestFiniteMagnitude
        let width = min(largest, max(Self.smallestWidth, press.frame.width + max(move.x, move.y / ratio))).rounded()
        window.setFrame(CGRect(x: press.frame.minX, y: press.frame.minY, width: width, height: (width * ratio).rounded()), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        self.press = nil
        if press.part == .picture, !moved { send(.leftMouseDown, event) }
        if press.part == .controls || (press.part == .picture && !moved) { send(.leftMouseUp, event) }
        if !bounds.contains(convert(event.locationInWindow, from: nil)) { leave() }
    }

    override func scrollWheel(with event: NSEvent) {}
}
