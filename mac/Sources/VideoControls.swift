import AppKit

struct ControlLook: Equatable {
    let opaque: Bool
    let contrast: Bool

    static var current: ControlLook {
        let workspace = NSWorkspace.shared
        return ControlLook(opaque: workspace.accessibilityDisplayShouldReduceTransparency,
                           contrast: workspace.accessibilityDisplayShouldIncreaseContrast)
    }

    static var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var isSolid: Bool { opaque || contrast }
}

final class ControlGlyph: NSView {
    private static let size: CGFloat = 18
    private let highlight = CALayer()
    private let symbol = CALayer()
    private let image: NSImage?
    private let inset: CGSize
    private let hoverOpacity: Float
    var isHovered = false { didSet { if isHovered != oldValue { update(0.105) } } }
    var isPressed = false { didSet { if isPressed != oldValue { update(isPressed ? 0.07 : 0.21); squeeze() } } }

    init(_ name: String, inset: CGSize, look: ControlLook) {
        image = NSImage(named: name)
        self.inset = inset
        hoverOpacity = look.contrast ? 0.14 : 0.075
        super.init(frame: .zero)
        wantsLayer = true
        highlight.backgroundColor = .white
        highlight.opacity = 0
        layer?.addSublayer(highlight)
        layer?.addSublayer(symbol)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.frame = bounds.insetBy(dx: inset.width, dy: inset.height)
        highlight.cornerRadius = highlight.bounds.height / 2
        symbol.bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        symbol.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        symbol.contentsScale = scale
        symbol.contents = image?.layerContents(forContentsScale: scale)
    }

    private func update(_ duration: Double) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(ControlLook.isStill ? 0 : duration)
        highlight.opacity = (isHovered ? hoverOpacity : 0) + (isPressed ? 0.072 : 0)
        CATransaction.commit()
    }

    private func squeeze() {
        guard !ControlLook.isStill else { return }
        let scale = isPressed ? 0.875 : 1
        let move = CASpringAnimation(keyPath: "transform.scale")
        move.fromValue = symbol.presentation()?.value(forKeyPath: "transform.scale") ?? 1
        move.toValue = scale
        move.stiffness = 1100
        move.damping = isPressed ? 66 : 32
        move.duration = move.settlingDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        symbol.setValue(scale, forKeyPath: "transform.scale")
        CATransaction.commit()
        symbol.add(move, forKey: "squeeze")
    }
}

final class ControlButton: NSButton {
    static let size = CGSize(width: 38, height: 34)
    private let glyph: ControlGlyph

    init(_ image: String, _ title: String, look: ControlLook, target: AnyObject, action: Selector) {
        glyph = ControlGlyph(image, inset: CGSize(width: 2, height: 2.5), look: look)
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        self.title = ""
        self.target = target
        self.action = action
        toolTip = L(title)
        setAccessibilityLabel(L(title))
        isBordered = false
        setButtonType(.momentaryChange)
        glyph.frame = bounds
        addSubview(glyph)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { glyph.isHovered = true }
    override func mouseExited(with event: NSEvent) { glyph.isHovered = false }
    override func viewDidHide() { glyph.isHovered = false }

    override func mouseDown(with event: NSEvent) {
        glyph.isPressed = true
        super.mouseDown(with: event)
        glyph.isPressed = false
    }
}

final class ControlPlate: NSView {
    private static let rise: CGFloat = 3
    private let look: ControlLook
    private var top: NSLayoutConstraint?
    private var restingTop: CGFloat = 0
    private(set) var isShown = false

    init(_ views: [NSView], size: CGSize, look: ControlLook) {
        self.look = look
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.cornerRadius = size.height / 2
        translatesAutoresizingMaskIntoConstraints = false
        let face = ControlFace(frame: bounds)
        face.look = look
        face.isDivided = views.count > 1
        for (index, view) in views.enumerated() {
            view.frame = CGRect(x: bounds.width / CGFloat(views.count) * CGFloat(index), y: 0,
                                width: bounds.width / CGFloat(views.count), height: bounds.height)
            face.addSubview(view)
        }
        addSubview(material(face))
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: size.width), heightAnchor.constraint(equalToConstant: size.height)])
        alphaValue = 0
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func attach(to view: NSView, top distance: CGFloat) {
        view.addSubview(self)
        restingTop = distance
        top = topAnchor.constraint(equalTo: view.topAnchor, constant: distance - Self.rise)
        top?.isActive = true
    }

    func show(_ on: Bool) {
        guard on != isShown else { return }
        isShown = on
        if on { isHidden = false }
        let still = ControlLook.isStill
        NSAnimationContext.runAnimationGroup { context in
            context.duration = still ? 0 : (on ? 0.16 : 0.13)
            context.timingFunction = on ? CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1) : CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = on ? 1 : 0
            top?.animator().constant = on || still ? restingTop : restingTop - Self.rise
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, !self.isShown { self.isHidden = true } }
        }
    }

    private func material(_ face: ControlFace) -> NSView {
        let radius = bounds.height / 2
        if look.isSolid {
            layer?.backgroundColor = NSColor(white: look.contrast ? 0.045 : 0.18, alpha: 1).cgColor
            layer?.borderColor = NSColor(white: 1, alpha: look.contrast ? 1 : 0.52).cgColor
            layer?.borderWidth = look.contrast ? 2 : 1
            return face
        }
        if #available(macOS 26.0, *) {
            layer?.backgroundColor = NSColor(white: 0, alpha: 0.1).cgColor
            let glass = NSGlassEffectView(frame: bounds)
            glass.appearance = NSAppearance(named: .darkAqua)
            glass.style = .clear
            glass.cornerRadius = radius
            glass.contentView = face
            return glass
        }
        let blur = NSVisualEffectView(frame: bounds)
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.material = .hudWindow
        blur.blendingMode = .withinWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = radius
        blur.layer?.masksToBounds = true
        blur.addSubview(face)
        return blur
    }
}

private final class ControlFace: NSView {
    var look = ControlLook(opaque: false, contrast: false)
    var isDivided = false

    override func draw(_ dirtyRect: NSRect) {
        if !look.isSolid { drawSheen() }
        guard isDivided else { return }
        let size = look.contrast ? CGSize(width: 2, height: 16) : CGSize(width: 1, height: 14)
        NSColor(white: 1, alpha: look.contrast ? 1 : 0.36).setFill()
        NSRect(x: bounds.midX - 1, y: bounds.midY - size.height / 2, width: size.width, height: size.height).fill()
    }

    private func drawSheen() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if #available(macOS 26.0, *) {
            NSColor(srgbRed: 0.045, green: 0.052, blue: 0.068, alpha: 0.55).setFill()
        } else {
            NSColor(white: 0, alpha: 0.59).setFill()
        }
        outline(0.5).fill()
        context.saveGState()
        outline(0.85).addClip()
        shade([(1, 0.135, 0), (1, 0, 0.27), (0, 0.02, 0.78), (0, 0.045, 1)], lean: 2)
        context.restoreGState()
        context.saveGState()
        context.addPath(outline(0.5).cgPath)
        context.setLineWidth(1)
        context.replacePathWithStrokedPath()
        context.clip()
        shade([(1, 0.55, 0), (1, 0.24, 0.22), (1, 0.075, 0.6), (1, 0.33, 1)], lean: 4)
        context.restoreGState()
    }

    private func outline(_ inset: CGFloat) -> NSBezierPath {
        let area = bounds.insetBy(dx: inset, dy: inset)
        return NSBezierPath(roundedRect: area, xRadius: area.height / 2, yRadius: area.height / 2)
    }

    private func shade(_ stops: [(white: CGFloat, alpha: CGFloat, place: CGFloat)], lean: CGFloat) {
        let colors = stops.map { NSColor(srgbRed: $0.white, green: $0.white, blue: $0.white, alpha: $0.alpha) }
        NSGradient(colors: colors, atLocations: stops.map(\.place), colorSpace: .sRGB)?
            .draw(from: NSPoint(x: bounds.midX - lean, y: bounds.maxY), to: NSPoint(x: bounds.midX + lean, y: bounds.minY),
                  options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
    }
}
