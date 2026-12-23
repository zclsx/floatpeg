import AppKit

final class MenuRow: NSView {
    enum Style { case normal, pinned, warning }

    private let style: Style
    let action: () -> Void
    var hovered = false { didSet { needsDisplay = true } }

    init(icon: NSImage?, title: String, detail: String? = nil, trailing: String? = nil, badge: String? = nil,
         style: Style = .normal, tip: String? = nil, radius: CGFloat = 12, action: @escaping () -> Void) {
        self.style = style
        self.action = action
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        toolTip = tip

        let image = NSImageView()
        image.image = icon
        image.imageScaling = .scaleProportionallyUpOrDown
        image.contentTintColor = style == .warning ? .systemOrange : .labelColor
        let side: CGFloat = style == .pinned ? 32 : 20
        image.widthAnchor.constraint(equalToConstant: side).isActive = true
        image.heightAnchor.constraint(equalToConstant: side).isActive = true

        let labels = NSStackView(views: [Self.label(title, size: 13, weight: style == .pinned ? .semibold : .regular, color: .labelColor)])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 1
        if let detail { labels.addArrangedSubview(Self.label(detail, size: 11, weight: .regular, color: .secondaryLabelColor)) }
        labels.setContentHuggingPriority(.defaultLow, for: .horizontal)
        labels.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [image, labels])
        row.spacing = 10
        row.distribution = .fill
        if let badge {
            let view = NSImageView(image: NSImage(systemSymbolName: badge, accessibilityDescription: nil) ?? NSImage())
            view.contentTintColor = .secondaryLabelColor
            view.setContentHuggingPriority(.required, for: .horizontal)
            row.addArrangedSubview(view)
        }
        if let trailing {
            let label = Self.label(trailing, size: 12, weight: .medium, color: .secondaryLabelColor)
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(label)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: style == .pinned ? 52 : 32)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel([title, detail, trailing].compactMap { $0 }.joined(separator: "，"))
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let color: NSColor = switch style {
        case .pinned: .controlAccentColor.withAlphaComponent(hovered ? 0.38 : 0.26)
        case .warning: .systemOrange.withAlphaComponent(hovered ? 0.3 : 0.18)
        case .normal: hovered ? .labelColor.withAlphaComponent(0.12) : .clear
        }
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = color.cgColor }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
    }
    override func accessibilityPerformPress() -> Bool { action(); return true }

    static func header(_ text: String) -> NSView {
        let label = label(text, size: 11, weight: .semibold, color: .secondaryLabelColor)
        return inset(label, height: 26, bottom: true)
    }

    static func note(_ text: String) -> NSView {
        inset(label(text, size: 12, weight: .regular, color: .secondaryLabelColor), height: 26, bottom: false)
    }

    static func divider() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        return inset(line, height: 11, bottom: false)
    }

    static func scroll(_ rows: [NSView], height: CGFloat) -> NSView {
        let stack = FlippedStack(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = stack
        rows.forEach { $0.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: height)
        ])
        return scroll
    }

    private static func inset(_ content: NSView, height: CGFloat, bottom: Bool) -> NSView {
        let view = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            view.heightAnchor.constraint(equalToConstant: height),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            bottom ? content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4)
                : content.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        return view
    }

    private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}

private final class FlippedStack: NSStackView {
    override var isFlipped: Bool { true }
}
