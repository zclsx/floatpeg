import AppKit

@MainActor
protocol VideoPanelDelegate: AnyObject {
    func videoClicked()
    func videoClosed()
}

final class VideoPanel: NSPanel {
    static let cornerRadius: CGFloat = 10
    var adjusted = false
    private let picture = CALayer()
    private let notice = NSTextField(labelWithString: L("video.loading"))

    init(actions: VideoPanelDelegate, frame: CGRect) {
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

    func setVisible(_ on: Bool) {
        alphaValue = on ? 1 : 0
        ignoresMouseEvents = !on
        if on { orderFrontRegardless() }
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = nil
        CATransaction.commit()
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
    private static let gripSize: CGFloat = 26
    private weak var actions: VideoPanelDelegate?
    private let picture: CALayer
    private let closeButton = NSButton()
    private let grip = NSImageView()
    private var press: (mouse: CGPoint, frame: CGRect, resizing: Bool)?
    private var moved = false

    init(actions: VideoPanelDelegate, picture: CALayer) {
        self.actions = actions
        self.picture = picture
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = VideoPanel.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        picture.contentsGravity = .resizeAspect
        layer?.addSublayer(picture)
        closeButton.image = NSImage(systemSymbolName: "pin.slash.fill", accessibilityDescription: L("mirror.unpin"))
        closeButton.toolTip = L("mirror.unpin")
        closeButton.isBordered = false
        closeButton.wantsLayer = true
        closeButton.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        closeButton.layer?.cornerRadius = 11
        closeButton.contentTintColor = .white
        closeButton.target = self
        closeButton.action = #selector(close)
        grip.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
        grip.contentTintColor = .white
        grip.wantsLayer = true
        grip.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        grip.layer?.cornerRadius = 6
        for control in [closeButton, grip] {
            control.isHidden = true
            control.translatesAutoresizingMaskIntoConstraints = false
            addSubview(control)
        }
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 22),
            grip.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            grip.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            grip.widthAnchor.constraint(equalToConstant: Self.gripSize),
            grip.heightAnchor.constraint(equalToConstant: Self.gripSize)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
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

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit is NSButton || hit == nil ? hit : self
    }
    override func mouseEntered(with event: NSEvent) { showControls(true) }
    override func mouseExited(with event: NSEvent) { if press == nil { showControls(false) } }

    private func showControls(_ on: Bool) {
        closeButton.isHidden = !on
        grip.isHidden = !on
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let corner = CGRect(x: bounds.maxX - Self.gripSize - 8, y: 0, width: Self.gripSize + 8, height: Self.gripSize + 8)
        press = (window.convertPoint(toScreen: event.locationInWindow), window.frame, corner.contains(event.locationInWindow))
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let press else { return }
        let mouse = window.convertPoint(toScreen: event.locationInWindow)
        let move = CGPoint(x: mouse.x - press.mouse.x, y: mouse.y - press.mouse.y)
        guard moved || hypot(move.x, move.y) > 4 else { return }
        moved = true
        (window as? VideoPanel)?.adjusted = true
        guard press.resizing else {
            return window.setFrameOrigin(CGPoint(x: press.frame.minX + move.x, y: press.frame.minY + move.y))
        }
        let ratio = press.frame.height / press.frame.width
        let largest = window.screen?.visibleFrame.width ?? .greatestFiniteMagnitude
        let width = min(largest, max(Self.smallestWidth, press.frame.width + max(move.x, -move.y / ratio)))
        window.setFrame(CGRect(x: press.frame.minX, y: press.frame.maxY - width * ratio, width: width, height: width * ratio), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        if press != nil, !moved { actions?.videoClicked() }
        press = nil
        showControls(bounds.contains(convert(event.locationInWindow, from: nil)))
    }

    override func scrollWheel(with event: NSEvent) {}
}
