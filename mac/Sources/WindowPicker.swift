import AppKit

@MainActor
final class WindowPicker {
    private let windows: [WindowInfo]
    private let onFinish: (WindowInfo?, WebVideo?) -> Void
    private var video: WebVideo?
    private var timer: Timer?
    private let border = BorderPanel()
    private var shields: [ShieldPanel] = []
    private var finished = false

    init(pinned: CGWindowID?, onFinish: @escaping (WindowInfo?, WebVideo?) -> Void) {
        let visible = WindowInfo.visible()
        windows = visible.filter { $0.id == pinned } + visible.filter { $0.id != pinned }
        self.onFinish = onFinish
    }

    func start() {
        shields = NSScreen.screens.map { screen in
            let shield = ShieldPanel(frame: screen.frame)
            shield.onMove = { [weak self] in self?.highlight() }
            shield.onClick = { [weak self] in
                self?.highlight()
                self?.finish(self?.hovered)
            }
            shield.onCancel = { [weak self] in self?.finish(nil) }
            shield.orderFrontRegardless()
            return shield
        }
        (shields.first { $0.frame.contains(NSEvent.mouseLocation) } ?? shields.first)?.makeKey()
        highlight()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.highlight() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func cancel() { finish(nil) }

    private var hovered: WindowInfo? {
        let point = ScreenSpace.mouse
        return windows.first { $0.bounds.contains(point) }
    }

    private func highlight() {
        guard let hovered else {
            video = nil
            return border.orderOut(nil)
        }
        let wantsWindow = NSEvent.modifierFlags.contains(.option)
        video = wantsWindow ? nil : findVideo(in: hovered)
        let frame = video?.frame.intersection(hovered.bounds) ?? hovered.bounds
        border.surround(ScreenSpace.flip(frame))
    }

    private func findVideo(in window: WindowInfo) -> WebVideo? {
        let point = ScreenSpace.mouse
        if let found = WebVideo.at(point, pid: window.pid) { return found }
        if let video, window.bounds.contains(video.frame), video.frame.contains(point) { return video }
        let above = CGPoint(x: point.x, y: point.y - 160)
        return WebVideo.at(above, pid: window.pid).flatMap { $0.frame.contains(point) ? $0 : nil }
    }

    private func finish(_ window: WindowInfo?) {
        guard !finished else { return }
        finished = true
        timer?.invalidate()
        border.orderOut(nil)
        shields.forEach { $0.orderOut(nil) }
        onFinish(window, window == nil ? nil : video)
    }
}

private final class ShieldPanel: NSPanel {
    var onMove: (() -> Void)?
    var onClick: (() -> Void)?
    var onCancel: (() -> Void)?

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = NSColor.black.withAlphaComponent(0.12)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        let view = ShieldView()
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: view))
        contentView = view
        makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { onCancel?() } }
    override func flagsChanged(with event: NSEvent) { onMove?() }
}

private final class ShieldView: NSView {
    private var panel: ShieldPanel? { window as? ShieldPanel }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { panel?.onMove?() }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { panel?.onClick?() }
    override func rightMouseUp(with event: NSEvent) { panel?.onCancel?() }
}
