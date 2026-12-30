import AppKit

final class PermissionCard: NSPanel {
    private let target: @MainActor () -> CGRect?
    private let heading = GlassWindow.text("", size: 15, weight: .semibold)
    private var timer: Timer?
    private var expires = Date.distantPast
    var onClose: (() -> Void)?
    var isBesideSettings: Bool { isVisible && target() != nil }

    init(target: @escaping @MainActor () -> CGRect?) {
        self.target = target
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        let close = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L("onboarding.dismiss"))!,
                             target: self, action: #selector(goBack))
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = L("onboarding.dismiss")
        let header = GlassWindow.row(heading, close)
        let hint = GlassWindow.text(L("onboarding.dragHint"), size: 13)
        let rows: [NSView] = [header, hint, PermissionDragView()]
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        rows.forEach { $0.widthAnchor.constraint(equalToConstant: 284).isActive = true }
        contentView = Glass.wrap(stack, radius: 22)
        setContentSize(stack.fittingSize)
    }

    func follow(_ step: Permissions.Step) {
        dismiss()
        guard step != .confirmation else { return }
        heading.stringValue = L(step == .accessibility ? "onboarding.accessibility" : "onboarding.screen")
        expires = Date().addingTimeInterval(300)
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        place()
    }

    @objc private func goBack() {
        dismiss()
        onClose?()
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        orderOut(nil)
    }

    private func place() {
        guard Date() < expires else { return dismiss() }
        guard let rect = target(),
              let screen = NSScreen.screens.max(by: { rect.overlap($0.frame) < rect.overlap($1.frame) }),
              rect.intersects(screen.frame) else {
            if isVisible { orderOut(nil) }
            return
        }
        let point = Self.origin(for: frame.size, beside: rect, in: screen.visibleFrame)
        if frame.origin != point { setFrameOrigin(point) }
        if !isVisible { orderFrontRegardless() }
    }

    static func origin(for size: CGSize, beside rect: CGRect, in area: CGRect) -> CGPoint {
        let edge = area.insetBy(dx: 8, dy: 8)
        let gap: CGFloat = 12
        let x = min(max(rect.maxX - size.width, edge.minX), edge.maxX - size.width)
        let y = min(max(rect.maxY - size.height - 64, edge.minY), edge.maxY - size.height)
        if rect.maxX + gap + size.width <= edge.maxX { return CGPoint(x: rect.maxX + gap, y: y) }
        if rect.minX - gap - size.width >= edge.minX { return CGPoint(x: rect.minX - size.width - gap, y: y) }
        if rect.minY - gap - size.height >= edge.minY { return CGPoint(x: x, y: rect.minY - size.height - gap) }
        if rect.maxY + gap + size.height <= edge.maxY { return CGPoint(x: x, y: rect.maxY + gap) }
        return edge.origin
    }

    static func settingsFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.apple.systempreferences",
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for info in windows {
            guard info[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 400, rect.height > 300 else { continue }
            return ScreenSpace.flip(rect)
        }
        return nil
    }
}

private extension CGRect {
    func overlap(_ other: CGRect) -> CGFloat {
        let part = intersection(other)
        return part.width * part.height
    }
}

final class PermissionDragView: NSStackView, NSDraggingSource {
    private var start: CGPoint?

    init() {
        super.init(frame: .zero)
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "FloatPeg"
        let label = NSStackView(views: [
            GlassWindow.text(name, size: 14, weight: .semibold),
            GlassWindow.text(L("onboarding.drag"), size: 12, color: .secondaryLabelColor)
        ])
        label.orientation = .vertical
        label.alignment = .leading
        label.spacing = 2
        let grip = NSImageView(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil)!)
        grip.contentTintColor = .secondaryLabelColor
        addArrangedSubview(icon)
        let row = GlassWindow.row(label, grip)
        row.setContentHuggingPriority(.defaultLow, for: .horizontal)
        addArrangedSubview(row)
        distribution = .fill
        edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 16)
        spacing = 8
        wantsLayer = true
        layer?.cornerRadius = 14
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(name + ", " + L("onboarding.drag"))
        setAccessibilityHelp(L("onboarding.dragHint"))
        updateColor()
    }

    required init?(coder: NSCoder) { nil }

    private func updateColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: CGPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
    override func mouseUp(with event: NSEvent) { start = nil }

    override func mouseDragged(with event: NSEvent) {
        let point = event.locationInWindow
        guard let start, hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
        self.start = nil
        let item = draggingItem(at: convert(point, from: nil))
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingItem(at cursor: CGPoint) -> NSDraggingItem {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(CGRect(x: cursor.x - 24, y: cursor.y - 24, width: 48, height: 48),
                              contents: NSApp.applicationIconImage)
        return item
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link] : []
    }
}
