import AppKit

@MainActor
final class PinSession: Session {
    let target: TargetWindow
    private let onEnd: (String?) -> Void
    let capture = WindowCapture()
    private(set) var panel: MirrorPanel!
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private(set) var bounds = CGRect.zero
    private(set) var mirroring = false
    var isConcealed = false {
        didSet {
            capture.setHidden(isConcealed)
            refresh()
        }
    }
    private var ended = false
    private var hasFrame = false
    private var restarts = CaptureRestarts()
    private var picture: WindowCapture.Picture?
    var surface: IOSurface? { picture?.surface }
    private var dragging = false
    private var dragTarget = CGPoint.zero
    private var settleDeadline: Date?

    init(target: TargetWindow, onEnd: @escaping (String?) -> Void) {
        self.target = target
        self.onEnd = onEnd
        panel = MirrorPanel(actions: self)
    }

    func start() {
        capture.onFrame = { [weak self] picture in
            guard let self else { return }
            self.picture = picture
            panel.show(picture.surface)
            if !hasFrame {
                hasFrame = true
                panel.invalidateShadow()
                refresh()
                if !ended { BorderPanel.flash(around: panel.frame, cornerRadius: picture.surface.cornerRadius(pointWidth: bounds.width)) }
            }
        }
        capture.onStop = { [weak self] error in self?.captureStopped(error) }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        startCapture()
    }

    func end(_ message: String? = nil) {
        guard !ended else { return }
        ended = true
        timer?.invalidate()
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        capture.stop()
        panel.orderOut(nil)
        Log.write("unpin \(message ?? "")")
        onEnd(message)
    }

    private func startCapture() {
        Task {
            do {
                try await capture.start(windowID: target.id)
                if ended { capture.stop() }
                Log.write("capture started window=\(target.id)")
            } catch {
                end(L("error.capture", error.localizedDescription))
            }
        }
    }

    private func captureStopped(_ error: Error) {
        Log.write("capture stopped: \(error.localizedDescription)")
        guard !ended else { return }
        guard target.bounds != nil, restarts.allows(at: ProcessInfo.processInfo.systemUptime) else { return end(L("error.captureStopped")) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !ended else { return }
            startCapture()
        }
    }

    private func refresh() {
        guard !ended, !dragging else { return }
        guard let current = target.bounds else { return end(L("error.windowClosed")) }
        if let deadline = settleDeadline {
            let arrived = hypot(current.minX - dragTarget.x, current.minY - dragTarget.y) < 1
            if arrived || Date() > deadline { settleDeadline = nil }
        }
        if settleDeadline == nil, current != bounds {
            if current.size != bounds.size { capture.resize(to: current.size) }
            bounds = current
            panel.place(at: current)
        }
        setMirroring(hasFrame && !isConcealed && !target.isInUse)
    }

    private func setMirroring(_ on: Bool) {
        guard on != mirroring else { return }
        mirroring = on
        panel.setMirroring(on)
        Log.write("mirroring=\(on)")
    }

    private func handOver(clickAt point: CGPoint) {
        Log.write("click")
        target.bringToFront()
        replayClick(at: point, attempts: 40)
    }

    private func replayClick(at point: CGPoint, attempts: Int) {
        guard !ended else { return }
        if target.isInUse, target.isTopmost(at: point) {
            setMirroring(false)
            Log.write("handover ok polls=\(40 - attempts)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                        .post(tap: .cghidEventTap)
                }
            }
        } else if attempts > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { [weak self] in
                self?.replayClick(at: point, attempts: attempts - 1)
            }
        } else {
            let blocked = ScreenConfirmation.isPrompting
            Log.write("handover timed out prompting=\(blocked)")
            if blocked { Toast.show(L("mirror.blocked"), in: panel.frame) }
        }
    }
}

extension PinSession: MirrorPanelDelegate {
    func mirrorClicked(at point: CGPoint) { handOver(clickAt: point) }
    func mirrorScrolled(_ event: CGEvent) {
        capture.wake()
        target.scroll(event)
    }

    func mirrorDragBegan() {
        dragging = true
        settleDeadline = nil
    }

    func mirrorDragEnded(at origin: CGPoint) {
        guard dragging else { return }
        dragging = false
        dragTarget = origin
        let target = target
        DispatchQueue.global(qos: .userInteractive).async { target.move(to: origin) }
        settleDeadline = Date().addingTimeInterval(1)
    }

    func mirrorUnpinned() { end() }
}

extension IOSurface {
    func cornerRadius(pointWidth: CGFloat) -> CGFloat {
        guard lock(options: .readOnly, seed: nil) == 0 else { return 0 }
        defer { unlock(options: .readOnly, seed: nil) }
        let limit = min(width, height, 160)
        let inset = (0..<limit).first { baseAddress.load(fromByteOffset: $0 * bytesPerRow + $0 * 4 + 3, as: UInt8.self) > 127 } ?? 0
        return CGFloat(inset) / (1 - 1 / 2.0.squareRoot()) * pointWidth / CGFloat(width)
    }
}
