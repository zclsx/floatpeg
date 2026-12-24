import AppKit

final class GlassButton: NSButton {
    static let glyphSize: CGFloat = 18
    private let glyph = NSImageView()

    init(_ image: String, _ title: String, size: CGSize, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        self.title = ""
        self.target = target
        self.action = action
        toolTip = L(title)
        setAccessibilityLabel(L(title))
        isBordered = false
        setButtonType(.momentaryChange)
        wantsLayer = true
        glyph.image = .template(image)
        glyph.contentTintColor = .labelColor
        glyph.wantsLayer = true
        glyph.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size.width),
            heightAnchor.constraint(equalToConstant: size.height),
            glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: Self.glyphSize),
            glyph.heightAnchor.constraint(equalToConstant: Self.glyphSize)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { shade(0.14) }
    override func mouseExited(with event: NSEvent) { shade(0) }
    override func viewDidHide() { shade(0) }

    override func mouseDown(with event: NSEvent) {
        shade(0.23)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { glyph.alphaValue = 0.7 }
        super.mouseDown(with: event)
        glyph.alphaValue = 1
        shade(0)
    }

    private func shade(_ amount: CGFloat) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(amount).cgColor
        }
    }
}

@MainActor
enum GlassBar {
    static func make(_ views: [NSView], height: CGFloat) -> NSView {
        let row = NSStackView(views: views.enumerated().flatMap { $0 == 0 ? [$1] : [divider(), $1] })
        row.spacing = 0
        row.wantsLayer = true
        row.layer?.cornerRadius = height / 2
        row.layer?.masksToBounds = true
        row.translatesAutoresizingMaskIntoConstraints = false
        let glass = Glass.wrap(row, radius: height / 2)
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.heightAnchor.constraint(equalToConstant: height).isActive = true
        return glass
    }

    private static func divider() -> NSView {
        let line = NSBox()
        line.boxType = .custom
        line.borderWidth = 0
        line.fillColor = .tertiaryLabelColor
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 14).isActive = true
        return line
    }

    static func grip(size: CGFloat) -> NSView {
        let image = NSImageView(image: .template("Grip"))
        image.contentTintColor = .labelColor
        image.translatesAutoresizingMaskIntoConstraints = false
        image.widthAnchor.constraint(equalToConstant: size).isActive = true
        image.heightAnchor.constraint(equalToConstant: size).isActive = true
        return make([image], height: size)
    }

    static func reveal(_ view: NSView) {
        guard view.isHidden else { return }
        view.isHidden = false
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        view.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            view.animator().alphaValue = 1
        }
    }
}

private extension NSImage {
    static func template(_ name: String) -> NSImage {
        let image = NSImage(named: name) ?? NSImage()
        image.isTemplate = true
        return image
    }
}
