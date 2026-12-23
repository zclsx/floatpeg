import AppKit

final class GlassPanel: NSPanel {
    static let margin: CGFloat = 40
    var onClose: (() -> Void)?
    private var monitor: Any?
    private var presented = false

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    override func mouseDown(with event: NSEvent) { dismiss() }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: moveSelection(1)
        case 126: moveSelection(-1)
        case 36, 76, 49: rows.first { $0.hovered }?.action()
        case 53: dismiss()
        default: break
        }
    }

    private var rows: [MenuRow] { Self.rows(in: contentView) }

    private static func rows(in view: NSView?) -> [MenuRow] {
        guard let view else { return [] }
        if let row = view as? MenuRow { return [row] }
        return view.subviews.flatMap { rows(in: $0) }
    }

    private func moveSelection(_ step: Int) {
        let rows = rows
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.hovered }
        let next = current.map { ($0 + step + rows.count) % rows.count } ?? (step > 0 ? 0 : rows.count - 1)
        rows.forEach { $0.hovered = false }
        rows[next].hovered = true
        rows[next].scrollToVisible(rows[next].bounds)
    }

    func present(_ rows: [NSView], below anchor: CGRect, width: CGFloat = 340, padding: CGFloat = 10, radius: CGFloat = 22) {
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
        stack.translatesAutoresizingMaskIntoConstraints = false
        rows.forEach { $0.widthAnchor.constraint(equalToConstant: width - padding * 2).isActive = true }
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        let glass = Glass.wrap(stack, radius: radius)
        glass.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(glass)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.margin),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Self.margin),
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Self.margin),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Self.margin)
        ])
        contentView = container
        let size = CGSize(width: width, height: stack.fittingSize.height)
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? anchor
        let x = min(max(anchor.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        setFrame(CGRect(x: x, y: anchor.minY - 6 - size.height, width: size.width, height: size.height)
            .insetBy(dx: -Self.margin, dy: -Self.margin), display: true)
        makeKeyAndOrderFront(nil)
        presented = true
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.dismiss()
            }
        }
    }

    func dismiss() {
        guard presented else { return }
        presented = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        orderOut(nil)
        onClose?()
    }
}
