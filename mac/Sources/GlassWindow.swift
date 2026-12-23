import AppKit

final class GlassWindow: NSWindow {
    private var previous: NSRunningApplication?

    init(title: String, width: CGFloat, rows: [NSView]) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        self.title = title
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 44, left: 24, bottom: 24, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        rows.forEach { $0.widthAnchor.constraint(equalToConstant: width - 48).isActive = true }
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        contentView = Glass.wrap(stack, radius: 16)
        setContentSize(CGSize(width: width, height: stack.fittingSize.height))
        center()
        NotificationCenter.default.addObserver(self, selector: #selector(appDeactivated),
                                               name: NSApplication.didResignActiveNotification, object: nil)
    }

    func present() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != getpid() { previous = front }
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func becomeKey() {
        super.becomeKey()
        level = .modalPanel
    }

    @objc private func appDeactivated() { level = .normal }

    override func close() {
        super.close()
        guard NSApp.isActive, let previous else { return }
        NSApp.yieldActivation(to: previous)
        previous.activate()
        self.previous = nil
    }

    static func text(_ string: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: string)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.isSelectable = false
        return label
    }

    static func row(_ leading: NSView, _ trailing: NSView) -> NSView {
        let row = NSStackView(views: [leading, trailing])
        row.distribution = .fill
        row.spacing = 16
        leading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        leading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row
    }
}
