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
    private lazy var unpinButton = GlassBar.make([
        GlassButton("Unpin", "mirror.unpin", size: CGSize(width: 70, height: 26), target: self, action: #selector(unpin))
    ], height: 26)
    private var press: NSEvent?
    private let drag = WindowDrag()
    private let titleBarHeight: CGFloat = 36

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
        unpinButton.isHidden = true
        addSubview(unpinButton)
        NSLayoutConstraint.activate([
            unpinButton.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            unpinButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5)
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

    private func updateControls(_ event: NSEvent) {
        if isInTitleBar(event) { GlassBar.reveal(unpinButton) } else { unpinButton.isHidden = true }
    }

    private func isInTitleBar(_ event: NSEvent) -> Bool {
        bounds.maxY - event.locationInWindow.y <= titleBarHeight
    }

    override func mouseDown(with event: NSEvent) { press = event }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let window, !drag.isActive, isInTitleBar(press) else { return }
        let start = press.locationInWindow, point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        self.press = nil
        actions?.mirrorDragBegan()
        drag.begin(window, with: press) { [weak self] in self?.actions?.mirrorDragEnded(at: $0) }
    }

    override func mouseUp(with event: NSEvent) {
        if press != nil { actions?.mirrorClicked(at: ScreenSpace.mouse) }
        press = nil
    }

    override func scrollWheel(with event: NSEvent) {
        if let event = event.cgEvent { actions?.mirrorScrolled(event) }
    }
}
