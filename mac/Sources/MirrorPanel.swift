import AppKit

@MainActor
protocol MirrorPanelDelegate: AnyObject {
    func mirrorClicked(at point: CGPoint)
    func mirrorScrolled(_ event: CGEvent)
    func mirrorDragBegan()
    func mirrorDragEnded(at origin: CGPoint)
    func mirrorUnpinned()
}

final class MirrorPanel: NSPanel {
    private let mirrorView = MirrorView()

    init(actions: MirrorPanelDelegate) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        mirrorView.actions = actions
        contentView = mirrorView
        setMirroring(false)
    }

    func setMirroring(_ on: Bool) {
        alphaValue = on ? 1 : 0
        ignoresMouseEvents = !on
        if on { orderFrontRegardless() } else { mirrorView.hideControls() }
    }

    func show(_ surface: IOSurface) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mirrorView.layer?.contents = surface
        CATransaction.commit()
    }

    func place(at bounds: CGRect) {
        let resized = frame.size != bounds.size
        setFrame(ScreenSpace.flip(bounds), display: true)
        if resized { invalidateShadow() }
    }
}

private final class MirrorView: NSView {
    weak var actions: MirrorPanelDelegate?
    private let unpinButton = NSButton()
    private var press: NSEvent?
    private var dragTimer: Timer?
    private var restingOrigin: CGPoint?
    private var restingTicks = 0
    private let titleBarHeight: CGFloat = 36

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
        unpinButton.image = NSImage(systemSymbolName: "pin.slash.fill", accessibilityDescription: L("mirror.unpin"))
        unpinButton.toolTip = L("mirror.unpin")
        unpinButton.isBordered = false
        unpinButton.wantsLayer = true
        unpinButton.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        unpinButton.layer?.cornerRadius = 11
        unpinButton.contentTintColor = .white
        unpinButton.target = self
        unpinButton.action = #selector(unpin)
        unpinButton.isHidden = true
        unpinButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(unpinButton)
        NSLayoutConstraint.activate([
            unpinButton.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            unpinButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            unpinButton.widthAnchor.constraint(equalToConstant: 64),
            unpinButton.heightAnchor.constraint(equalToConstant: 22)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func hideControls() { unpinButton.isHidden = true }

    @objc private func unpin() { actions?.mirrorUnpinned() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { updateControls(event) }
    override func mouseMoved(with event: NSEvent) { updateControls(event) }
    override func mouseExited(with event: NSEvent) { unpinButton.isHidden = true }

    private func updateControls(_ event: NSEvent) { unpinButton.isHidden = !isInTitleBar(event) }

    private func isInTitleBar(_ event: NSEvent) -> Bool {
        bounds.maxY - event.locationInWindow.y <= titleBarHeight
    }

    override func mouseDown(with event: NSEvent) { press = event }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let window, dragTimer == nil, isInTitleBar(press) else { return }
        let start = press.locationInWindow, point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        self.press = nil
        restingOrigin = nil
        restingTicks = 0
        actions?.mirrorDragBegan()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackDrag() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
        window.performDrag(with: press)
    }

    override func mouseUp(with event: NSEvent) {
        if press != nil { actions?.mirrorClicked(at: ScreenSpace.mouse) }
        press = nil
    }

    private func trackDrag() {
        guard NSEvent.pressedMouseButtons & 1 == 0, let window else { return }
        let origin = ScreenSpace.bounds(of: CGWindowID(window.windowNumber))?.origin ?? ScreenSpace.flip(window.frame).origin
        restingTicks = origin == restingOrigin ? restingTicks + 1 : 0
        restingOrigin = origin
        guard restingTicks >= 3 else { return }
        dragTimer?.invalidate()
        dragTimer = nil
        actions?.mirrorDragEnded(at: origin)
    }

    override func scrollWheel(with event: NSEvent) {
        if let event = event.cgEvent { actions?.mirrorScrolled(event) }
    }
}
