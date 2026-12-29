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
    let capture = WindowCapture(includesChildren: false)
    private(set) var panel: VideoPanel!
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private let keys = KeyRelay()
    private var bounds = CGRect.zero
    private var seenBounds: CGRect
    private var steady = false
    private var captured = CGSize.zero
    private(set) var crop: CGRect?
    private(set) var surface: IOSurface?
    private(set) var visible = false
    var isConcealed = false {
        didSet {
            capture.setHidden(isConcealed)
            if isConcealed { videoLeft() } else { draw() }
            refresh()
        }
    }
    private static let patience: TimeInterval = 3
    private static let settling: TimeInterval = 2
    private static let restingInterval: TimeInterval = 0.45
    private static let handoverLimit: TimeInterval = 0.4
    private static let handoverRest: TimeInterval = 0.03
    private static let unseenRecheck: TimeInterval = 0.25
    private var unseenUntil = 0.0
    private var lastFrame: CGRect
    private var ended = false
    private var hiding: Hiding
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var lastInput = 0.0
    private var primed = false
    private var loan = FocusLoan()
    private var lender: TargetWindow?
    private var handover: TimeInterval?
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
        hiding = Hiding(inUse: target.isInUse)
        panel = VideoPanel(actions: self, frame: ScreenSpace.flip(video.frame))
    }

    func start() {
        capture.onFrame = { [weak self] surface in self?.receive(surface) }
        capture.onStop = { [weak self] error in self?.captureStopped(error) }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self else { return }
                if app?.processIdentifier == self.target.pid { self.returnFocus() }
                self.refresh()
            }
        }
        keys.start()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
        timer.tolerance = 0.02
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
        keys.stop()
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        returnFocus()
        carry(hiding.end(on: .current))
        capture.stop()
        if panel.adjusted { Settings.floatFrame = panel.frame }
        panel.orderOut(nil)
        Log.write("video unpin \(message ?? "")")
        onEnd(message)
    }

    private func receive(_ surface: IOSurface) {
        guard !ended, !isPausedPicture(surface) else { return }
        self.surface = surface
        if !isConcealed { draw() }
    }

    private func isPausedPicture(_ surface: IOSurface) -> Bool {
        guard hiding.isAway, let crop, surface.isBlack(in: crop) else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        if now < unseenUntil { return true }
        guard ScreenSpace.isCovered(target.id) else { return false }
        unseenUntil = now + Self.unseenRecheck
        return true
    }

    private func beat() {
        let now = ProcessInfo.processInfo.systemUptime
        let resting = hiding.isAway && steady && now - lastInput > Self.settling
        if resting, now - lastTick < Self.restingInterval { return }
        refresh()
    }

    private func refresh() {
        guard !ended else { return }
        guard let current = target.bounds else { return waitForWindow() }
        missingSince = nil
        let now = ProcessInfo.processInfo.systemUptime, isFull = target.isFullScreen
        let isFocused = target.isInUse, inUse = loan.counts(inUse: isFocused, at: now)
        if isFocused, loan.isReturning { lender?.focus() }
        carry(hiding.tick(current, isFull: isFull, inUse: inUse, elapsed: now - lastTick, on: .current))
        lastTick = now
        if isReturning {
            if isFull { setVisible(false) }
            return
        }
        if hiding.isAway {
            bounds = current
            look()
            return setVisible(true)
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
        showIfReady()
    }

    private func showIfReady() { setVisible(hiding.floating && sight != .away && !panel.isBlank) }

    private var isReturning: Bool { if case .returning = hiding.place { true } else { false } }

    private func carry(_ orders: [Hiding.Order]) {
        for order in orders {
            switch order {
            case .putAway(let home): HiddenWindow.putAway(target, home: home)
            case .move(let origin): target.move(to: origin)
            case .focus: target.bringToFront()
            case .settle: HiddenWindow.release()
            }
        }
    }

    private func hideWindow() {
        guard !ended, hiding.floating, !hiding.isAway, let frame = sight.frame else { return }
        let orders = hiding.hide(bounds, isFull: target.isFullScreen, known: HiddenWindow.home(of: target.id), on: .current)
        guard hiding.isAway else { return }
        if !panel.adjusted { panel.setFrame(ScreenSpace.flip(frame), display: true) }
        primed = false
        Log.write("video window hidden home=\(bounds.origin)")
        carry(orders)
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
        let video = video, target = target, bounds = bounds, last = lastFrame, away = hiding.isAway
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
        guard !ended, !isReturning else { return }
        guard let window else { return steady = false }
        let previous = sight
        steady = latest == .away || (latest.frame == previous.frame && window == seenBounds)
        if !hiding.isAway, !steady, let old = previous.frame, offset(latest.frame, window) != offset(old, seenBounds) {
            panel.clear()
            setVisible(false)
        }
        seenBounds = window
        self.video = video
        if case .unknown(let frame) = latest, sight == .away, frame == lastFrame { return }
        sight = latest
        if !hiding.isAway, case .clear(let frame) = latest { lastFrame = frame }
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
        if !hiding.isAway, !isReturning { showIfReady() }
        hideWindow()
        if hiding.isAway { panel.fit(CGSize(width: area.width * bounds.width, height: area.height * bounds.height)) }
    }

    private func matches(_ surface: IOSurface) -> Bool {
        abs(CGFloat(surface.width) / CGFloat(surface.height) - bounds.width / bounds.height) < 0.01
    }

    private func currentCrop() -> CGRect? { sight.frame.flatMap { FloatShape.crop(of: $0, in: bounds) } }

    private func setVisible(_ on: Bool) {
        let on = on && !isConcealed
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
        borrowFocus()
        press(at: point)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, !ended, !panel.isKeyWindow else { return }
            returnFocus()
        }
    }

    private func borrowFocus() {
        let sibling = target.focusedSibling
        if loan.owner == nil { lender = sibling }
        loan.take(from: sibling?.id)
        if sibling != nil, let point = point(at: CGPoint(x: 0.5, y: 0.5)) { press(at: point) }
    }

    private func press(at point: CGPoint) {
        target.sendMouse(.leftMouseDown, at: point)
        target.sendMouse(.leftMouseUp, at: CGPoint(x: point.x, y: 4))
    }

    private func returnFocus() {
        if loan.giveBack(at: ProcessInfo.processInfo.systemUptime) { lender?.focus() }
    }

    func videoMouse(_ type: CGEventType, at place: CGPoint) {
        guard hiding.isAway, let point = point(at: place) else { return }
        if type != .leftMouseDragged { lastInput = ProcessInfo.processInfo.systemUptime }
        capture.wake()
        prime()
        if type == .leftMouseDown {
            handover = nil
            keys.drop()
            borrowFocus()
        }
        target.sendMouse(type, at: point)
    }

    func videoKey(_ event: NSEvent) {
        guard hiding.isAway, sight != .away, let event = event.cgEvent?.copy() else { return }
        lastInput = ProcessInfo.processInfo.systemUptime
        capture.wake()
        target.send(event)
    }

    private func point(at place: CGPoint) -> CGPoint? {
        guard sight != .away, let crop else { return nil }
        return FloatShape.point(at: place, in: crop, of: bounds.size)
    }

    func videoLateKey(_ event: NSEvent) { keys.keep(event) }

    func videoLeft() {
        guard handover == nil, panel.isKeyWindow || loan.owner != nil else { return }
        keys.hold()
        handover = ProcessInfo.processInfo.systemUptime + Self.handoverLimit
        returnFocus()
        handOver()
    }

    private func handOver() {
        guard !ended, let limit = handover else { return }
        let isWaiting = loan.owner != nil && target.isInUse && ProcessInfo.processInfo.systemUptime < limit
        guard !isWaiting else {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.handOver() }
        }
        panel.releaseKeyboard()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.handoverRest) { [weak self] in
            guard let self, handover == limit else { return }
            handover = nil
            keys.deliver()
        }
    }

    func videoReturned() {
        loan = FocusLoan()
        carry(hiding.giveBack(on: .current))
        target.bringToFront()
        refresh()
    }
    func videoClosed() { end() }
}
