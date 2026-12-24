import AppKit

@MainActor
final class VideoSession: Session {
    let target: TargetWindow
    private var video: WebVideo
    private let watcher = DispatchQueue(label: "floatpeg.video", qos: .userInitiated)
    private var looking = false
    private var sight: WebVideo.Sight
    private var missingSince: Date?
    private let onEnd: (String?) -> Void
    private let capture = WindowCapture()
    private(set) var panel: VideoPanel!
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var bounds = CGRect.zero
    private var seenBounds: CGRect
    private var steady = false
    private var captured = CGSize.zero
    private(set) var crop: CGRect?
    private(set) var surface: IOSurface?
    private(set) var visible = false
    private static let patience: TimeInterval = 3
    private var lastFrame: CGRect
    private var ended = false
    private var hidden: HiddenWindow?
    private var returning: HiddenWindow?
    private var primed = false
    private var exposedSince: Date?
    private var floating = true
    private var inUse: Bool
    private var returnDeadline = Date.distantPast
    private var restarts = 0

    init?(target: TargetWindow, video: WebVideo, onEnd: @escaping (String?) -> Void) {
        guard let bounds = target.bounds else { return nil }
        self.target = target
        self.video = video
        sight = .clear(video.frame)
        lastFrame = video.frame
        seenBounds = bounds
        self.onEnd = onEnd
        self.bounds = bounds
        captured = bounds.size
        inUse = target.isInUse
        panel = VideoPanel(actions: self, frame: ScreenSpace.flip(video.frame))
    }

    func start() {
        capture.onFrame = { [weak self] surface in self?.receive(surface) }
        capture.onStop = { [weak self] error in self?.captureStopped(error) }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
        BorderPanel.flash(around: panel.frame, cornerRadius: VideoPanel.cornerRadius)
        startCapture()
    }

    func end(_ message: String? = nil) {
        guard !ended else { return }
        ended = true
        timer?.invalidate()
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let home = (hidden ?? returning)?.home { target.move(to: home) }
        HiddenWindow.recover()
        capture.stop()
        panel.orderOut(nil)
        Log.write("video unpin \(message ?? "")")
        onEnd(message)
    }

    private func receive(_ surface: IOSurface) {
        guard !ended else { return }
        self.surface = surface
        draw()
    }

    private func refresh() {
        guard !ended else { return }
        guard let current = target.bounds else { return waitForWindow() }
        missingSince = nil
        followFocus()
        if let hidden { return stayHidden(hidden, current) }
        if let returning {
            guard comeHome(returning, from: current) else { return }
        }
        if current != bounds {
            bounds = current
            steady = false
            if current.size != captured {
                captured = current.size
                panel.clear()
                capture.resize(to: current.size)
            }
        }
        look()
        setVisible(floating && sight != .away)
    }

    private func followFocus() {
        let now = target.isInUse
        defer { inUse = now }
        if now, !inUse, floating { return giveBack() }
        if !now, Date() > returnDeadline { floating = true }
    }

    private func giveBack() {
        floating = false
        returnDeadline = Date().addingTimeInterval(1)
        guard let hidden else { return }
        self.hidden = nil
        returning = hidden
        target.move(to: hidden.home)
    }

    private func comeHome(_ window: HiddenWindow, from current: CGRect) -> Bool {
        if window.isFullScreen(current) {
            setVisible(false)
            return false
        }
        guard HiddenWindow.isReachable(current) else {
            target.move(to: window.home)
            return false
        }
        returning = nil
        HiddenWindow.recover()
        return true
    }

    private func stayHidden(_ hidden: HiddenWindow, _ current: CGRect) {
        bounds = current
        if hidden.isFullScreen(current) { return videoReturned() }
        if !HiddenWindow.isReachable(current) {
            exposedSince = nil
        } else {
            let since = exposedSince ?? Date()
            exposedSince = since
            if Date().timeIntervalSince(since) > 1.5 {
                exposedSince = nil
                hidden.putAway()
            }
        }
        look()
        setVisible(true)
    }

    private func hideWindow() {
        guard floating, hidden == nil, returning == nil, !ended, let frame = sight.frame,
              let away = HiddenWindow(target, bounds: bounds) else { return }
        if !panel.adjusted { panel.setFrame(ScreenSpace.flip(frame), display: true) }
        hidden = away
        primed = false
        Log.write("video window hidden home=\(away.home)")
    }

    private func waitForWindow() {
        let since = missingSince ?? Date()
        missingSince = since
        setVisible(false)
        if Date().timeIntervalSince(since) > Self.patience { end(L("error.windowClosed")) }
    }

    private func look() {
        guard !looking else { return }
        looking = true
        let video = video, target = target, bounds = bounds, last = lastFrame, away = hidden != nil
        watcher.async { [weak self] in
            var found = video
            var sight = away ? video.frameInsidePage().map { .clear($0) } ?? .away : video.look(in: target.id, of: target.pid)
            if !away, sight == .away, ScreenSpace.topWindow(of: target.pid, at: CGPoint(x: last.midX, y: last.midY)) == target.id,
               let other = WebVideo.at(CGPoint(x: last.midX, y: last.midY), pid: target.pid) {
                found = other
                sight = other.look(in: target.id, of: target.pid)
            }
            let settled = target.bounds == bounds
            DispatchQueue.main.async { self?.update(found, sight, seenIn: settled ? bounds : nil) }
        }
    }

    private func update(_ video: WebVideo, _ latest: WebVideo.Sight, seenIn window: CGRect?) {
        looking = false
        guard !ended, returning == nil else { return }
        guard let window else { return steady = false }
        let previous = sight
        steady = latest == .away || (latest.frame == previous.frame && window == seenBounds)
        if !steady, let old = previous.frame, offset(latest.frame, window) != offset(old, seenBounds) { panel.clear() }
        seenBounds = window
        self.video = video
        if case .unknown(let frame) = latest, sight == .away, frame == lastFrame { return }
        sight = latest
        if hidden == nil, case .clear(let frame) = latest { lastFrame = frame }
        draw()
    }

    private func offset(_ frame: CGRect?, _ window: CGRect) -> CGRect? { frame?.offsetBy(dx: -window.minX, dy: -window.minY) }

    private func draw() {
        if sight == .away {
            crop = nil
            return panel.clear()
        }
        guard steady, bounds == seenBounds, let surface, matches(surface), let area = currentCrop() else { return }
        crop = area
        panel.show(surface, crop: area)
        hideWindow()
        if hidden != nil { panel.fit(CGSize(width: area.width * bounds.width, height: area.height * bounds.height)) }
    }

    private func matches(_ surface: IOSurface) -> Bool {
        abs(CGFloat(surface.width) / CGFloat(surface.height) - bounds.width / bounds.height) < 0.01
    }

    private func currentCrop() -> CGRect? {
        guard let frame = sight.frame, bounds.insetBy(dx: -1, dy: -1).contains(frame) else { return nil }
        return CGRect(x: (frame.minX - bounds.minX) / bounds.width, y: (frame.minY - bounds.minY) / bounds.height,
                      width: frame.width / bounds.width, height: frame.height / bounds.height)
    }

    private func setVisible(_ on: Bool) {
        guard on != visible else { return }
        visible = on
        panel.setVisible(on)
        Log.write("video visible=\(on)")
    }

    private func startCapture() {
        Task {
            do {
                try await capture.start(windowID: target.id)
                if ended { capture.stop() }
                Log.write("video capture started window=\(target.id)")
            } catch {
                end(L("error.capture", error.localizedDescription))
            }
        }
    }

    private func captureStopped(_ error: Error) {
        Log.write("video capture stopped: \(error.localizedDescription)")
        guard !ended else { return }
        guard restarts < 5 else { return end(L("error.captureStopped")) }
        restarts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !ended else { return }
            startCapture()
        }
    }
}

extension VideoSession: VideoPanelDelegate {
    private func prime() {
        guard !primed, let point = point(at: CGPoint(x: 0.5, y: 0.5)) else { return }
        primed = true
        target.sendMouse(.leftMouseDown, at: point)
        target.sendMouse(.leftMouseUp, at: CGPoint(x: point.x, y: 4))
    }

    func videoMouse(_ type: CGEventType, at place: CGPoint) {
        guard hidden != nil, let point = point(at: place) else { return }
        prime()
        target.sendMouse(type, at: point)
    }

    func videoKey(_ event: NSEvent) {
        guard hidden != nil, sight != .away, let event = event.cgEvent?.copy() else { return }
        target.send(event)
    }

    private func point(at place: CGPoint) -> CGPoint? {
        guard sight != .away, let crop else { return nil }
        return CGPoint(x: (crop.minX + place.x * crop.width) * bounds.width, y: (crop.minY + place.y * crop.height) * bounds.height)
    }

    func videoReturned() {
        giveBack()
        target.bringToFront()
        refresh()
    }
    func videoClosed() { end() }
}
