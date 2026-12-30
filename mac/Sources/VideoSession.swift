import AppKit

@MainActor
final class VideoSession: Session {
    let target: TargetWindow
    private let reader: PageReader
    private var tracking: Tracking
    private var missingSince: Date?
    private var checking = false
    private var unchecked: WindowCapture.Picture?
    private var flight: FlightPanel?
    private var isFlying = false
    private var slides = false
    private var isSliding = false
    private let onEnd: (String?) -> Void
    let capture = WindowCapture(includesChildren: false, patience: 15)
    private(set) var panel: VideoPanel!
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private let keys = KeyRelay()
    private var bounds = CGRect.zero
    private var captured = CGSize.zero
    var crop: CGRect? { tracking.crop }
    private var picture: WindowCapture.Picture?
    var surface: IOSurface? { picture?.surface }
    private(set) var visible = false
    var isConcealed = false {
        didSet {
            capture.setHidden(isConcealed)
            if isConcealed {
                land()
                setVisible(false)
                videoLeft()
            } else { draw() }
            refresh()
        }
    }
    private static let patience: TimeInterval = 3
    private static let settling: TimeInterval = 2
    private static let restingInterval: TimeInterval = 0.45
    private static let handoverLimit: TimeInterval = 0.4
    private static let handoverRest: TimeInterval = 0.03
    private static let moving: TimeInterval = 0.6
    private static let guardLimit: TimeInterval = 1.5
    private static let flightLead: TimeInterval = 0.035
    private static let departureLimit: TimeInterval = 0.25
    private static let unseenRecheck: TimeInterval = 0.25
    private var unseenUntil = 0.0
    private var movingUntil = 0.0
    private var hover: CGPoint?
    private var ended = false
    private var hiding: Hiding
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var lastInput = 0.0
    private var primed = false
    private var priming = false
    private var loan = FocusLoan()
    private var lender: TargetWindow?
    private var handover: TimeInterval?
    private var restarts = CaptureRestarts()

    #if TESTING
    var probe: String { reader.video.probe }
    var isCurtained: Bool { tracking.sight == .away }
    var received = 0, accepted = 0, lag = 0.0
    var isAirborne: Bool { isFlying }
    #endif

    init?(target: TargetWindow, video: WebVideo, onEnd: @escaping (String?) -> Void) {
        guard let bounds = target.bounds else { return nil }
        self.target = target
        reader = PageReader(video: video, target: target)
        tracking = Tracking(video: video.frame, window: bounds, address: target.address)
        self.onEnd = onEnd
        self.bounds = bounds
        captured = bounds.size
        hiding = Hiding(inUse: target.isInUse)
        panel = VideoPanel(actions: self, frame: ScreenSpace.flip(video.frame))
        slides = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        flight = makeFlight(over: video.frame)
        flight?.guardClicks(in: ScreenSpace.flip(video.frame))
    }

    func start() {
        capture.onFrame = { [weak self] picture in self?.receive(picture) }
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
        if !panel.adjusted { BorderPanel.flash(around: panel.frame, cornerRadius: VideoPanel.cornerRadius) }
        startCapture()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.guardLimit) { [weak self] in
            guard let self, !isFlying else { return }
            flight?.guardClicks(in: nil)
        }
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
        land()
        dropFlight()
        panel.orderOut(nil)
        Log.write("video unpin \(message ?? "")")
        onEnd(message)
    }

    private func receive(_ picture: WindowCapture.Picture) {
        #if TESTING
        (received, lag) = (received + 1, ProcessInfo.processInfo.systemUptime - picture.time)
        #endif
        guard !ended, picture.time >= tracking.trustedFrom, !isPausedPicture(picture.surface) else { return }
        unchecked = picture
        checkPage()
    }

    private func checkPage() {
        guard !checking, let picture = unchecked else { return }
        (checking, unchecked) = (true, nil)
        let check = tracking.check()
        reader.check { [weak self] standing in
            guard let self else { return }
            checking = false
            judge(picture, check, standing)
            checkPage()
        }
    }

    private func judge(_ picture: WindowCapture.Picture, _ check: Tracking.Check, _ standing: Tracking.Standing) {
        guard !ended else { return }
        switch tracking.judge(check, standing, at: ProcessInfo.processInfo.systemUptime) {
        case .accept: accept(picture)
        case .refuse: draw()
        case .retake: unchecked = nil
        }
    }

    private func accept(_ picture: WindowCapture.Picture) {
        #if TESTING
        accepted += 1
        #endif
        self.picture = picture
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
        let resting = hiding.isAway && tracking.isSteady && now - lastInput > Self.settling
        if resting, now - lastTick < Self.restingInterval { return }
        refresh()
    }

    private var isMoving: Bool { hiding.isAway && ProcessInfo.processInfo.systemUptime < movingUntil }

    private func refresh() {
        guard !ended, !isMoving, !isFlying else { return }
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
            if current.size != captured {
                captured = current.size
                panel.clear()
                capture.resize(to: current.size)
            }
        }
        look()
        showIfReady()
    }

    private func showIfReady() { setVisible(hiding.floating && tracking.sight != .away && !panel.isBlank) }

    private var isReturning: Bool { if case .returning = hiding.place { true } else { false } }

    private func carry(_ orders: [Hiding.Order]) {
        for order in orders {
            switch order {
            case .putAway(let home): HiddenWindow.putAway(target, home: home)
            case .move(let origin): target.jump(to: origin)
            case .focus: target.bringToFront()
            case .settle: HiddenWindow.release()
            }
        }
    }

    private func hideWindow() {
        guard !ended, hiding.floating, !hiding.isAway, let frame = tracking.sight.frame, !isFlying else { return }
        var plan = hiding
        let isLeaving = !plan.hide(bounds, isFull: target.isFullScreen, known: HiddenWindow.home(of: target.id), on: .current).isEmpty
        if !panel.adjusted { panel.setFrame(ScreenSpace.flip(frame), display: true) }
        guard isLeaving, !isConcealed, let picture, let crop,
              let flight = flight ?? makeFlight(over: frame), flight.frame.contains(panel.frame) else {
            dropFlight()
            showIfReady()
            return putAway()
        }
        self.flight = flight
        isFlying = true
        isSliding = slides && panel.frame != ScreenSpace.flip(frame)
        slides = false
        let covers = WindowInfo.visible().prefix { $0.id != target.id }.map { ScreenSpace.flip($0.bounds) }
        flight.load(picture, crop: crop, window: ScreenSpace.flip(bounds), video: isSliding ? ScreenSpace.flip(frame) : nil, behind: covers)
        panel.setVisible(!isSliding)
        flight.guardClicks(in: ScreenSpace.flip(frame).union(panel.frame))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flightLead) { [weak self] in
            guard let self, self.flight === flight else { return }
            let origin = bounds.origin
            putAway()
            depart(from: origin, before: ProcessInfo.processInfo.systemUptime + Self.departureLimit)
        }
    }

    private func depart(from origin: CGPoint, before limit: TimeInterval) {
        guard isFlying, let flight else { return }
        guard !hiding.isAway || target.bounds?.origin != origin || ProcessInfo.processInfo.systemUptime > limit else {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in self?.depart(from: origin, before: limit) }
        }
        flight.depart(to: panel.frame) { [weak self] in
            MainActor.assumeIsolated { self?.land(flight) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + FlightPanel.duration * 2) { [weak self] in self?.land(flight) }
    }

    private func land(_ expected: FlightPanel? = nil) {
        guard isFlying, let landed = flight, expected == nil || expected === landed else { return }
        (isFlying, isSliding) = (false, false)
        flight = nil
        panel.setVisible(visible)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flightLead) { landed.orderOut(nil) }
        guard let place = hover else { return }
        hover = nil
        videoMouse(.leftMouseDragged, at: place)
    }

    private func dropFlight() {
        flight?.orderOut(nil)
        flight = nil
    }

    private func makeFlight(over video: CGRect) -> FlightPanel? {
        let center = ScreenSpace.flip(CGRect(x: video.midX, y: video.midY, width: 0, height: 0)).origin
        return NSScreen.screens.first { $0.frame.contains(center) }.map { FlightPanel(on: $0) }
    }

    private func putAway() {
        guard !ended, hiding.floating, !hiding.isAway, tracking.sight.frame != nil else { return }
        let orders = hiding.hide(bounds, isFull: target.isFullScreen, known: HiddenWindow.home(of: target.id), on: .current)
        guard hiding.isAway else { return }
        primed = false
        Log.write("video window hidden home=\(bounds.origin)")
        carry(orders)
        guard !orders.isEmpty else { return }
        movingUntil = ProcessInfo.processInfo.systemUptime + Self.moving
        tracking.parked()
        reader.handFocusToNext()
    }

    private func waitForWindow() {
        let since = missingSince ?? Date()
        missingSince = since
        setVisible(false)
        if Date().timeIntervalSince(since) > Self.patience { end(L("error.windowClosed")) }
    }

    private var scene: Tracking.Scene {
        Tracking.Scene(window: bounds, isAway: hiding.isAway, isReturning: isReturning, isMoving: isMoving, now: ProcessInfo.processInfo.systemUptime)
    }

    private func look() {
        guard tracking.ask() else { return }
        let query = PageReader.Query(window: bounds, last: tracking.lastFrame, expected: tracking.expected(in: bounds),
                                     address: tracking.address, isAway: hiding.isAway)
        reader.look(query) { [weak self] in self?.hear($0) }
    }

    private func hear(_ reading: PageReader.Reading) {
        guard !ended else { return }
        let lostSince = tracking.lostSince, scene = scene
        for effect in tracking.receive(reading.answer, in: scene) {
            switch effect {
            case .adopt: reader.adopt(reading)
            case .blank:
                panel.clear()
                setVisible(false)
            case .rebuildPages: target.describePages(true)
            case .retake: capture.wake()
            }
        }
        if let lostSince, tracking.lostSince == nil { Log.write("video found again after \(Int((scene.now - lostSince) * 1000))ms") }
        draw()
    }

    private func draw() {
        switch tracking.picture(in: scene, fits: surface.map(matches) ?? false) {
        case .curtain:
            panel.clear()
            land()
            if !hiding.isAway { setVisible(false) }
        case .hold: break
        case .show(let area): show(area)
        }
    }

    private func show(_ area: CGRect) {
        guard let surface else { return }
        panel.show(surface, crop: area)
        if isSliding { flight?.show(surface, crop: area) }
        hideWindow()
        if !hiding.isAway, !isReturning { showIfReady() }
        if hiding.isAway { panel.fit(CGSize(width: area.width * bounds.width, height: area.height * bounds.height)) }
    }

    private func matches(_ surface: IOSurface) -> Bool {
        abs(CGFloat(surface.width) / CGFloat(surface.height) - bounds.width / bounds.height) < 0.01
    }

    private func setVisible(_ on: Bool) {
        let on = on && !isConcealed
        guard on != visible else { return }
        visible = on
        if !isSliding { panel.setVisible(on) }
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
        guard restarts.allows(at: ProcessInfo.processInfo.systemUptime) else { return end(L("error.captureStopped")) }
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
        priming = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.priming = false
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
        hover = type == .leftMouseDragged && isFlying ? place : nil
        guard hover == nil, tracking.allowsInput(reader.standing) else { return }
        if type != .leftMouseDragged { lastInput = ProcessInfo.processInfo.systemUptime }
        capture.wake()
        prime()
        if type == .leftMouseDown {
            handover = nil
            keys.drop()
            if priming, loan.owner != nil { lender?.focus() }
            borrowFocus()
        }
        target.sendMouse(type, at: point)
    }

    func videoKey(_ event: NSEvent) {
        guard hiding.isAway, crop != nil, tracking.allowsInput(reader.standing), let event = event.cgEvent?.copy() else { return }
        lastInput = ProcessInfo.processInfo.systemUptime
        capture.wake()
        target.send(event)
    }

    private func point(at place: CGPoint) -> CGPoint? {
        guard let crop else { return nil }
        return FloatShape.point(at: place, in: crop, of: bounds.size)
    }

    func videoLateKey(_ event: NSEvent) { keys.keep(event) }

    func videoLeft() {
        hover = nil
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
