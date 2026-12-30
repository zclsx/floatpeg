#if TESTING
import AppKit
import ScreenCaptureKit

extension AppDelegate {
    func testControls(_ pid: pid_t, folder: String) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func mark(_ name: String) { Log.write("vt mark \(name) ms=\(Int(Date().timeIntervalSince1970 * 1000)) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "") key=\((session as? VideoSession)?.panel.isKeyWindow ?? false)") }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
        for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
        guard let video = WebVideo.at(probe, pid: pid) else { return Log.write("vt done no-video") }
        pin(target, video: video)
        await wait(2)
        guard let panel = (session as? VideoSession)?.panel else { return Log.write("vt done no-session") }
        for _ in 0..<120 where CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!) < 8 { await wait(0.5) }
        guard CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!) >= 8 else { return Log.write("vt done busy") }
        let start = ScreenSpace.mouse
        let work = pid_t(UserDefaults.standard.integer(forKey: "test-work"))
        NSRunningApplication(processIdentifier: work)?.activate(options: [])
        await wait(1)
        Log.write("vt ready visible=\((session as? VideoSession)?.visible ?? false)")
        func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { let f = ScreenSpace.flip(panel.frame); return CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y) }
        func glide(_ type: CGEventType, _ from: CGPoint, _ to: CGPoint) async {
            for step in 1...12 { let t = CGFloat(step) / 12; mouse(type, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)); await wait(0.02) }
        }
        func click(_ point: CGPoint) async { mouse(.mouseMoved, point); await wait(0.1); mouse(.leftMouseDown, point); await wait(0.05); mouse(.leftMouseUp, point); await wait(0.6) }
        func press(_ code: CGKeyCode) async { guard NSWorkspace.shared.frontmostApplication?.processIdentifier == (session as? VideoSession == nil || (session as? VideoSession)?.visible == false ? pid : work) else { return Log.write("vt not-front") }; for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap); await wait(0.03) }; await wait(0.5) }
        let outside = CGPoint(x: ScreenSpace.flip(panel.frame).maxX + 60, y: ScreenSpace.flip(panel.frame).maxY + 60)
        mark("jump-in-and-stay"); mouse(.mouseMoved, at(0.4, 0.4)); await wait(1)
        await capture(panel.frame, to: "\(folder)/c-still.png")
        mouse(.mouseMoved, outside); await wait(0.5)
        mark("hover"); await glide(.mouseMoved, outside, at(0.5, 0.4)); await wait(0.5)
        await capture(panel.frame, to: "\(folder)/c-hover.png")
        mark("type-before-click"); await press(0)
        mark("click-pause"); await click(at(0.5, 0.4))
        mark("right"); await press(124)
        mark("left"); await press(123)
        mark("space"); await press(49)
        mark("drag-progress"); mouse(.mouseMoved, at(0.2, 0.912)); await wait(0.1); mouse(.leftMouseDown, at(0.2, 0.912)); await glide(.leftMouseDragged, at(0.2, 0.912), at(0.7, 0.912)); mouse(.leftMouseUp, at(0.7, 0.912)); await wait(0.6)
        mark("click-play-button"); await click(at(0.04, 0.96))
        await capture(panel.frame, to: "\(folder)/c-seek.png")
        mark("leave-and-type"); await glide(.mouseMoved, at(0.5, 0.5), outside); await wait(0.4); mark("typed"); await press(0); await press(49); await press(124)
        let before = panel.frame
        mark("move-float"); mouse(.mouseMoved, at(0.5, 0.4)); await wait(0.1); mouse(.leftMouseDown, at(0.5, 0.4)); let from = at(0.5, 0.4); await glide(.leftMouseDragged, from, CGPoint(x: from.x + 100, y: from.y + 60)); mouse(.leftMouseUp, CGPoint(x: from.x + 100, y: from.y + 60)); await wait(0.4)
        Log.write("vt moved \(before) -> \(panel.frame)")
        let corner = at(0.985, 0.03)
        mark("resize"); mouse(.mouseMoved, corner); await wait(0.1); mouse(.leftMouseDown, corner); await glide(.leftMouseDragged, corner, CGPoint(x: corner.x - 300, y: corner.y + 168)); mouse(.leftMouseUp, CGPoint(x: corner.x - 300, y: corner.y + 168)); await wait(0.4)
        Log.write("vt resized \(panel.frame)")
        await capture(panel.frame, to: "\(folder)/c-small.png")
        mark("small-click"); await click(at(0.5, 0.4))
        let first = panel.frame
        for _ in 1...4 {
            for shift in [-400.0, 400.0] {
                let from = at(0.985, 0.03), to = CGPoint(x: from.x + shift, y: from.y)
                mouse(.mouseMoved, from); await wait(0.1); mouse(.leftMouseDown, from); await glide(.leftMouseDragged, from, CGPoint(x: to.x, y: from.y - shift * 0.5625)); mouse(.leftMouseUp, CGPoint(x: to.x, y: from.y - shift * 0.5625)); await wait(0.2)
            }
        }
        Log.write("vt resized-4-times \(first) -> \(panel.frame)")
        mark("theater"); await click(at(0.89, 0.96)); await wait(1.5)
        Log.write("vt theater panel=\(panel.frame) crop=\((session as? VideoSession)?.crop ?? .zero)")
        mouse(.mouseMoved, at(0.5, 0.5)); await wait(0.5)
        await capture(panel.frame, to: "\(folder)/c-theater.png")
        mark("theater-play"); await click(at(0.025, 0.95))
        mark("theater-off"); await click(at(0.925, 0.95)); await wait(1.5)
        Log.write("vt theater-off panel=\(panel.frame)")
        mark("fullscreen"); await click(at(0.965, 0.96)); await wait(2.5)
        Log.write("vt fullscreen window=\(target.bounds ?? .zero) visible=\((session as? VideoSession)?.visible ?? false) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")")
        if target.isFullScreen { await press(53); await wait(2.5) }
        Log.write("vt after-fullscreen window=\(target.bounds ?? .zero) visible=\((session as? VideoSession)?.visible ?? false)")
        mark("grip-tip"); mouse(.mouseMoved, at(0.96, 0.08)); await wait(3)
        await capture(panel.frame.insetBy(dx: -90, dy: -40), to: "\(folder)/c-grip.png")
        let edge = at(0.985, 0.03)
        mark("smallest"); mouse(.mouseMoved, edge); await wait(0.1); mouse(.leftMouseDown, edge); await glide(.leftMouseDragged, edge, CGPoint(x: edge.x - 500, y: edge.y + 280)); mouse(.leftMouseUp, CGPoint(x: edge.x - 500, y: edge.y + 280)); await wait(0.3)
        func inside(_ x: CGFloat, _ y: CGFloat) -> CGPoint { let f = ScreenSpace.flip(panel.frame); return CGPoint(x: f.minX + x, y: f.minY + y) }
        mouse(.mouseMoved, inside(67, 25)); await wait(0.4)
        await capture(panel.frame, to: "\(folder)/c-smallest.png")
        Log.write("vt smallest \(panel.frame)")
        mark("return-button"); await click(inside(67, 25)); await wait(1)
        Log.write("vt returned window=\(target.bounds ?? .zero) visible=\((session as? VideoSession)?.visible ?? false) frontIsBrowser=\(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)")
        NSRunningApplication(processIdentifier: work)?.activate(options: []); await wait(2)
        Log.write("vt switched window=\(target.bounds ?? .zero) visible=\((session as? VideoSession)?.visible ?? false)")
        mark("unpin-button"); await click(inside(29, 25)); await wait(1)
        Log.write("vt unpinned=\(session == nil)")
        pin(target)
        NSRunningApplication(processIdentifier: work)?.activate(options: []); await wait(2)
        let title = CGPoint(x: window.bounds.minX + 40, y: window.bounds.minY + 18)
        mouse(.mouseMoved, CGPoint(x: title.x + 300, y: title.y)); await wait(0.2); mouse(.mouseMoved, title); await wait(0.5)
        if let mirror = (session as? PinSession)?.panel {
            await capture(mirror.frame, to: "\(folder)/c-window.png")
            mark("window-unpin"); await click(title); await wait(0.5)
            Log.write("vt window-unpinned=\(session == nil)")
        }
        mouse(.mouseMoved, start)
        mark("end")
        session?.end(nil)
        Log.write("vt closed window=\(target.bounds ?? .zero)")
        Log.write("vt done controls")
        NSApp.terminate(nil)
    }

    func testFull(_ pid: pid_t, folder: String) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let home = window.bounds, work = NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))
        func see(_ point: CGPoint) async -> WebVideo? {
            for _ in 0..<5 { _ = WebVideo.at(point, pid: pid); await wait(0.1) }
            return WebVideo.at(point, pid: pid)
        }
        func state(_ name: String) {
            let video = session as? VideoSession
            Log.write("vt \(name) window=\(target.bounds ?? .zero) full=\(target.isFullScreen) panel=\(video.map { ScreenSpace.flip($0.panel.frame) } ?? .zero) crop=\(video?.crop ?? .zero) visible=\(video?.visible ?? false)")
        }
        guard let video = await see(CGPoint(x: home.minX + 400, y: home.minY + 400)) else { return Log.write("vt done no-video") }
        pin(target, video: video)
        await wait(1)
        work?.activate(options: [])
        await wait(3)
        state("hidden")
        if let panel = (session as? VideoSession)?.panel {
            let frame = ScreenSpace.flip(panel.frame), start = ScreenSpace.mouse
            func move(_ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
            for index in 1...4 {
                move(CGPoint(x: frame.maxX + 60, y: frame.maxY + 60)); await wait(3.6)
                Log.write("vt mark re-enter-\(index) ms=\(Int(Date().timeIntervalSince1970 * 1000)) front= key=false")
                move(CGPoint(x: frame.minX + 300, y: frame.minY + 200)); await wait(0.5)
            }
            Log.write("vt mark re-enter-end ms=\(Int(Date().timeIntervalSince1970 * 1000)) front= key=false")
            move(start)
        }
        (session as? VideoSession)?.videoReturned()
        await wait(2)
        target.setFullScreen(true)
        await wait(3)
        guard let again = await see(CGPoint(x: 500, y: 500)) else { target.setFullScreen(false); return Log.write("vt done no-video-in-full") }
        await capture(ScreenSpace.flip(again.frame), to: "\(folder)/full-before.png")
        pin(target, video: again)
        await wait(2)
        state("full-pinned")
        if let panel = (session as? VideoSession)?.panel { await capture(panel.frame, to: "\(folder)/full-pinned.png") }
        target.setFullScreen(false)
        await wait(3)
        work?.activate(options: [])
        await wait(3)
        state("left-full")
        target.setFullScreen(true)
        await wait(4)
        state("full-while-hidden")
        session?.end(nil)
        await wait(1)
        target.setFullScreen(false)
        await wait(3)
        Log.write("vt back-home=\(target.bounds == home) window=\(target.bounds ?? .zero)")
        Log.write("vt done full")
        NSApp.terminate(nil)
    }

    func testReselect(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
        for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
        guard let video = WebVideo.at(probe, pid: pid) else { return Log.write("vt done no-video") }
        pin(target, video: video)
        await wait(1)
        NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))?.activate(options: [])
        await wait(3)
        let hidden = target.bounds?.origin != window.bounds.origin
        (session as? VideoSession)?.videoReturned()
        await wait(2)
        select(window)
        await wait(1)
        let whole = (session as? PinSession)?.target.id == window.id, home = target.bounds?.origin == window.bounds.origin
        select(window)
        await wait(0.5)
        Log.write("vt reselect hidden=\(hidden) whole=\(whole) home=\(home) thenUnpinned=\(session == nil)")
        Log.write("vt done reselect")
        NSApp.terminate(nil)
    }

    func testHold(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
        for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
        guard let video = WebVideo.at(probe, pid: pid) else { return Log.write("vt done no-video") }
        pin(target, video: video)
        await wait(1)
        NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))?.activate(options: [])
        await wait(3)
        Log.write("vt holding visible=\((session as? VideoSession)?.visible ?? false) window=\(target.bounds?.origin ?? .zero)")
        await wait(22)
        session?.end(nil)
        await wait(1)
        Log.write("vt done hold window=\(target.bounds?.origin ?? .zero)")
        NSApp.terminate(nil)
    }

    private func pinVideo(of pid: pid_t, settle: Bool = true) async -> VideoSession? {
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return nil }
        target.bringToFront()
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
        for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); try? await Task.sleep(nanoseconds: 100_000_000) }
        guard let video = WebVideo.at(probe, pid: pid) else { return nil }
        pin(target, video: video)
        guard settle else { return session as? VideoSession }
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))?.activate(options: [])
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        return session as? VideoSession
    }

    func testCover(_ pid: pid_t) async {
        guard let video = await pinVideo(of: pid) else { return Log.write("vt done no-video") }
        let app = AXUIElementCreateApplication(pid_t(UserDefaults.standard.integer(forKey: "test-work")))
        var found: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &found)
        guard let found else { return Log.write("vt done no-work-window") }
        let work = found as! AXUIElement
        for round in 1...3 {
            for isFull in [true, false] {
                AXUIElementSetAttributeValue(work, "AXFullScreen" as CFString, isFull as CFBoolean)
                let start = ProcessInfo.processInfo.systemUptime
                var last = "", shownBlack = 0, samples = 0, changes = 0, seed: UInt32 = 0
                while ProcessInfo.processInfo.systemUptime - start < (isFull ? 9 : 4) {
                    let onScreen = WindowInfo.visible().contains { $0.pid == pid }
                    let shown = video.panel.picture.contents as? IOSurface
                    let isBlack = shown?.isBlack(in: video.crop ?? .zero) ?? true
                    let state = "arrivedBlack=\(video.surface?.isBlack(in: video.crop ?? .zero) ?? true) shownBlack=\(isBlack) onScreen=\(onScreen) visible=\(video.visible)"
                    if state != last { Log.write("vt cover \(round) full=\(isFull) ms=\(Int((ProcessInfo.processInfo.systemUptime - start) * 1000)) \(state)"); last = state }
                    samples += 1
                    if isBlack { shownBlack += 1 }
                    if let shown, shown.seed != seed { seed = shown.seed; changes += 1 }
                    try? await Task.sleep(nanoseconds: 40_000_000)
                }
                Log.write("vt covered \(round) full=\(isFull) covered=\(ScreenSpace.isCovered(video.target.id)) shownBlack=\(shownBlack)/\(samples) changes=\(changes)")
            }
        }
        let cover = NSWindow(contentRect: NSScreen.screens[0].frame, styleMask: .borderless, backing: .buffered, defer: false)
        cover.isReleasedWhenClosed = false
        cover.backgroundColor = .darkGray
        cover.orderFrontRegardless()
        var black = 0, changes = 0, seed: UInt32 = 0
        for _ in 0..<150 {
            let shown = video.panel.picture.contents as? IOSurface
            if shown?.isBlack(in: video.crop ?? .zero) ?? true { black += 1 }
            if let shown, shown.seed != seed { seed = shown.seed; changes += 1 }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        Log.write("vt same-desktop-cover covered=\(ScreenSpace.isCovered(video.target.id)) shownBlack=\(black)/150 changes=\(changes) onScreen=\(WindowInfo.visible().contains { $0.pid == pid })")
        cover.orderOut(nil)
        session?.end(nil)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        Log.write("vt done cover")
        NSApp.terminate(nil)
    }

    func testUncover(_ pid: pid_t) async {
        guard let video = await pinVideo(of: pid) else { return Log.write("vt done no-video") }
        let app = AXUIElementCreateApplication(pid_t(UserDefaults.standard.integer(forKey: "test-work")))
        var found: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &found)
        guard let found else { return Log.write("vt done no-work-window") }
        let work = found as! AXUIElement
        var flashes = 0
        for round in 1...10 {
            AXUIElementSetAttributeValue(work, "AXFullScreen" as CFString, kCFBooleanTrue)
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), let display = content.displays.first else { return Log.write("vt done no-display") }
            let settings = SCStreamConfiguration()
            settings.sourceRect = ScreenSpace.flip(video.panel.frame).insetBy(dx: 40, dy: 40)
            settings.width = Int(settings.sourceRect.width)
            settings.height = Int(settings.sourceRect.height)
            settings.pixelFormat = kCVPixelFormatType_32BGRA
            settings.showsCursor = false
            settings.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            let eye = ScreenEye()
            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: settings, delegate: nil)
            try? stream.addStreamOutput(eye, type: .screen, sampleHandlerQueue: eye.queue)
            try? await stream.startCapture()
            try? await Task.sleep(nanoseconds: 300_000_000)
            eye.queue.sync { eye.start() }
            AXUIElementSetAttributeValue(work, "AXFullScreen" as CFString, kCFBooleanFalse)
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            try? await stream.stopCapture()
            let (frames, black) = eye.queue.sync { (eye.frames, eye.black) }
            if !black.isEmpty { flashes += 1 }
            Log.write("vt uncover \(round) screenFrames=\(frames) black=\(black.prefix(8))ms")
        }
        session?.end(nil)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        Log.write("vt done uncover flashes=\(flashes)/10")
        NSApp.terminate(nil)
    }

    func testPace(_ pid: pid_t) async {
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        func measure(_ name: String, _ capture: WindowCapture) async {
            let used = cpu(), start = now()
            await wait(8)
            Log.write("vt perf \(name) cpu=\(String(format: "%.2f", (cpu() - used) / (now() - start) * 100)) rate=\(capture.rate)")
        }
        let work = pid_t(UserDefaults.standard.integer(forKey: "test-work"))
        guard let still = WindowInfo.visible().last(where: { $0.pid == work }), let target = TargetWindow.find(still) else { return Log.write("vt done no-window") }
        pin(target)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        await wait(2)
        guard let whole = session as? PinSession else { return Log.write("vt done no-session") }
        var last: [UInt32]?, changes: [(Double, Double)] = []
        let end = now() + 20.5
        while now() < end {
            if let surface = whole.surface, surface.samples(phase: 4) != last {
                last = surface.samples(phase: 4)
                changes.append((now(), surface.redEdge * 1500))
            }
            await wait(0.004)
        }
        var burst: [(Double, Double)] = []
        for change in changes + [(.infinity, 0)] {
            if let previous = burst.last, change.0 - previous.0 > 1 {
                if let first = burst.firstIndex(where: { $0.1 >= 0 }) { burst.removeFirst(first) }
                let gaps = zip(burst.dropFirst(), burst).map { ($0.0 - $1.0) * 1000 }
                if burst.count > 5 { Log.write("vt burst pictures=\(burst.count) firstSeenAt=\(Int(burst[0].1))ms longestGap=\(Int(gaps.max() ?? 0))ms") }
                burst = []
            }
            burst.append(change)
        }
        session?.end(nil)
        guard let video = await pinVideo(of: pid) else { return Log.write("vt done no-video") }
        await measure("video", video.capture)
        for round in 1...4 {
            toggleConcealed()
            if round == 1 { await wait(0.5); await measure("hidden-video", video.capture) } else { await wait(2.3) }
            let before = video.surface?.samples(phase: 4), start = now()
            toggleConcealed()
            var fresh = -1.0, black = 0, blank = 0
            while now() - start < 1 {
                if fresh < 0, video.surface?.samples(phase: 4) != before { fresh = now() - start }
                if (video.panel.picture.contents as? IOSurface)?.isBlack(in: video.crop ?? .zero) ?? true { black += 1 }
                if !video.visible { blank += 1 }
                await wait(0.004)
            }
            Log.write("vt reveal \(round) freshAfter=\(Int(fresh * 1000))ms black=\(black) invisible=\(blank) rate=\(video.capture.rate)")
        }
        session?.end(nil)
        await wait(1.5)
        Log.write("vt done pace")
        NSApp.terminate(nil)
    }

    func testSetup(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func changes(_ surface: () -> IOSurface?) async -> Int {
            var last: [UInt32]?, count = 0
            let end = ProcessInfo.processInfo.systemUptime + 2
            while ProcessInfo.processInfo.systemUptime < end {
                if let next = surface()?.samples(phase: 4), next != last { (last, count) = (next, count + 1) }
                await wait(0.004)
            }
            return count / 2
        }
        guard let video = await pinVideo(of: pid) else { return Log.write("vt done no-video") }
        await Log.write("vt playing perSecond=\(changes { video.surface })")
        toggleConcealed()
        await wait(2)
        WindowCapture.failures = 3
        toggleConcealed()
        await wait(3)
        await Log.write("vt afterRefusals perSecond=\(changes { video.surface }) left=\(WindowCapture.failures)")
        video.capture.breakDown()
        await wait(3)
        await Log.write("vt afterBreak perSecond=\(changes { video.surface }) visible=\(video.visible)")
        session?.end(nil)
        await wait(1.5)
        guard let window = WindowInfo.visible().first(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let original = target.bounds?.size ?? .zero
        WindowCapture.startDelay = 1_500_000_000
        for (round, size) in [CGSize(width: 900, height: 800), original].enumerated() {
            pin(target)
            await wait(1)
            target.resize(to: size)
            await wait(3)
            let bounds = target.bounds?.size ?? .zero, whole = session as? PinSession, surface = whole?.surface
            Log.write("vt startResize \(round) window=\(bounds) picture=\(surface?.width ?? 0)x\(surface?.height ?? 0)")
            session?.end(nil)
            await wait(0.5)
        }
        pin(target)
        await wait(0.8)
        session?.end(nil)
        await wait(2.5)
        Log.write("vt done setup")
        NSApp.terminate(nil)
    }

    func testEarly(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
        func click(_ point: CGPoint) async { mouse(.leftMouseDown, point); await wait(0.06); mouse(.leftMouseUp, point) }
        func moving(_ video: VideoSession) async -> Int {
            var last: [UInt32]?, count = 0
            let end = ProcessInfo.processInfo.systemUptime + 1
            while ProcessInfo.processInfo.systemUptime < end {
                if let next = video.surface?.samples(phase: 4), next != last { (last, count) = (next, count + 1) }
                await wait(0.01)
            }
            return count
        }
        let id = CGWindowID(UserDefaults.standard.integer(forKey: "test-window")), defaults = UserDefaults.standard
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid && (id == 0 || $0.id == id) }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let start = ScreenSpace.mouse
        let center = CGPoint(x: window.bounds.minX + defaults.double(forKey: "test-x"), y: window.bounds.minY + defaults.double(forKey: "test-y"))
        for delay in [0.3, 2] {
            target.bringToFront()
            await wait(1)
            startPicking()
            await wait(0.3)
            mouse(.mouseMoved, center)
            await wait(1)
            let picked = ProcessInfo.processInfo.systemUptime
            await click(center)
            while ProcessInfo.processInfo.systemUptime - picked < 0.06 + delay {
                if (session as? VideoSession)?.visible == true { break }
                await wait(0.002)
            }
            Log.write("vt mark \(delay)-floated=\(Int((ProcessInfo.processInfo.systemUptime - picked) * 1000))ms")
            await wait(max(0, 0.06 + delay - (ProcessInfo.processInfo.systemUptime - picked)))
            guard let video = session as? VideoSession else { Log.write("vt early no-session"); session?.end(nil); continue }
            let frame = ScreenSpace.flip(video.panel.frame)
            let button = CGPoint(x: frame.minX + defaults.double(forKey: "test-bx"), y: frame.maxY - defaults.double(forKey: "test-by"))
            mouse(.mouseMoved, button)
            await wait(0.12)
            for attempt in 1...4 {
                if attempt == 3 {
                    NSRunningApplication(processIdentifier: pid_t(defaults.integer(forKey: "test-work")))?.activate(options: [])
                    await wait(1)
                }
                Log.write("vt mark \(delay)-click\(attempt) ms=\(Int(Date().timeIntervalSince1970 * 1000)) key=\(video.panel.isKeyWindow) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "") focused=\(TargetWindow.focused()?.id == target.id)")
                await click(button)
                await wait(0.8)
                if let folder = defaults.string(forKey: "test-shots") { await capture(video.panel.frame, to: "\(folder)/early-\(delay)-\(attempt).png") }
            }
            session?.end(nil)
            await wait(1)
        }
        mouse(.mouseMoved, start)
        Log.write("vt done early")
        NSApp.terminate(nil)
    }

    func testStart(_ pid: pid_t) async {
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        let id = CGWindowID(UserDefaults.standard.integer(forKey: "test-window")), defaults = UserDefaults.standard
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid && (id == 0 || $0.id == id) }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let center = CGPoint(x: window.bounds.minX + defaults.double(forKey: "test-x"), y: window.bounds.minY + defaults.double(forKey: "test-y"))
        for round in 1...4 {
            target.bringToFront()
            await wait(1)
            for _ in 0..<5 { _ = WebVideo.at(center, pid: pid); await wait(0.1) }
            guard let video = WebVideo.at(center, pid: pid) else { Log.write("vt start no-video"); continue }
            let film = defaults.string(forKey: "test-film").map { ScreenFilm(folder: "\($0)/\(round)") }
            await film?.start()
            if defaults.bool(forKey: "test-far") { Settings.floatFrame = CGRect(x: 1487, y: 482, width: 889, height: 500) }
            let start = now()
            pin(target, video: video)
            let pinned = now()
            guard let session = session as? VideoSession else { return }
            var stalls: [String] = [], changes: [Double] = [], last: [UInt32]?, before = now(), path: [String] = [], place = session.panel.frame, events: [String] = [], wasVisible = false, wasAway = false
            while now() - start < 4 {
                if session.isAirborne { await wait(0.02); before = now(); continue }
                let time = now()
                if time - before > 0.03 { stalls.append("\(Int((before - start) * 1000))+\(Int((time - before) * 1000))") }
                if session.panel.frame != place { place = session.panel.frame; path.append("\(Int((time - start) * 1000)):\(Int(place.minX))") }
                if session.visible != wasVisible { wasVisible.toggle(); events.append("visible=\(wasVisible)@\(Int((time - start) * 1000))") }
                let away = (target.bounds?.minX ?? 0) > window.bounds.minX + 5
                if away != wasAway { wasAway = away; events.append("away=\(away)@\(Int((time - start) * 1000))") }
                if let next = (session.panel.picture.contents as? IOSurface)?.samples(phase: 4), next != last { last = next; changes.append(time - start) }
                before = now()
                await wait(0.003)
            }
            let gaps = zip(changes.dropFirst(), changes).filter { $0.0 - $0.1 > 0.07 }.map { "\(Int($0.1 * 1000))+\(Int(($0.0 - $0.1) * 1000))" }
            let halves = (0..<8).map { half in changes.filter { Int($0 * 2) == half }.count }
            Log.write("vt start \(round) pin=\(Int((pinned - start) * 1000)) first=\(Int((changes.first ?? -1) * 1000)) \(events) stalls=\(stalls) gaps=\(gaps) per500ms=\(halves)")
            await film?.finish()
            self.session?.end(nil)
            await wait(1)
        }
        Log.write("vt done start")
        NSApp.terminate(nil)
    }

    func testTabs(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func ask(_ path: String, _ method: String = "GET") async -> Any? {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:9333/json/\(path)")!)
            request.httpMethod = method
            guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
            return try? JSONSerialization.jsonObject(with: data)
        }
        func press(_ title: String) -> Bool {
            func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
            }
            func search(_ element: AXUIElement, _ depth: Int) -> AXUIElement? {
                let role = read(element, kAXRoleAttribute) as? String
                if role == "AXRadioButton" {
                    let name = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { read(element, $0) as? String }.joined()
                    return name.contains(title) ? element : nil
                }
                guard depth < 14, role != "AXWebArea" else { return nil }
                for child in read(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                    if let found = search(child, depth + 1) { return found }
                }
                return nil
            }
            guard let tab = search(AXUIElementCreateApplication(pid), 0) else { return false }
            return AXUIElementPerformAction(tab, kAXPressAction as CFString) == .success
        }
        let defaults = UserDefaults.standard, page = defaults.string(forKey: "test-page") ?? "count.html", flicks = defaults.bool(forKey: "test-flick")
        let first = (await ask("list") as? [[String: Any]])?.first { ($0["type"] as? String) == "page" }?["id"] as? String ?? ""
        _ = await ask("new?http://127.0.0.1:8792/\(page)", "PUT")
        await wait(1)
        _ = await ask("activate/\(first)")
        await wait(1)
        func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
        func shown(_ video: VideoSession) -> Bool {
            guard !video.isCurtained, let surface = video.surface, let crop = video.crop else { return false }
            return surface.isBlue(at: CGPoint(x: crop.midX, y: crop.midY)) && surface.isBlue(at: CGPoint(x: crop.minX + crop.width * 0.2, y: crop.midY))
        }
        func count() async -> String {
            let pages = await ask("list") as? [[String: Any]] ?? []
            return pages.compactMap { $0["title"] as? String }.first { $0.hasPrefix("other") } ?? "nil"
        }
        var leaks = 0, back = 0, start = await count()
        let first0 = start, delays = [2, 0.7, 0.4, 0.3, 0.2, 0.15, 0.1, 0.05], gaps = [0.02, 0.035, 0.05, 0.07], home = ScreenSpace.mouse
        for round in 0..<16 {
            if defaults.bool(forKey: "test-far") { Settings.floatFrame = CGRect(x: 1487, y: 482, width: 889, height: 500) }
            guard let video = await pinVideo(of: pid, settle: false) else { return Log.write("vt done no-video") }
            let delay = delays[round % delays.count]
            await wait(delay)
            let frame = ScreenSpace.flip(video.panel.frame)
            let point = CGPoint(x: frame.midX, y: frame.minY + frame.height * (round % 2 == 0 ? 0.5 : 0.93))
            let clicks = !flicks && delay > 0.3
            if clicks { mouse(.mouseMoved, point) }
            await wait(0.02)
            let began = ProcessInfo.processInfo.systemUptime
            let pressed = press("other")
            await wait(gaps[round % gaps.count])
            if clicks { mouse(.leftMouseDown, point) }
            var exposed = 0, gone = -1, times: [Int] = []
            func look() {
                guard shown(video) else { return }
                exposed += 1
                times.append(Int((ProcessInfo.processInfo.systemUptime - began) * 1000))
            }
            for step in 0..<(flicks ? 0 : 200) {
                if step == 6, clicks { mouse(.leftMouseUp, point) }
                look()
                if gone < 0, video.isCurtained { gone = Int((ProcessInfo.processInfo.systemUptime - began) * 1000) }
                await wait(0.005)
            }
            let after = await count()
            let returned = Int((ProcessInfo.processInfo.systemUptime - began) * 1000)
            _ = press("player")
            for _ in 0..<300 {
                look()
                await wait(0.005)
            }
            let isBack = session === video && video.visible && !video.panel.isBlank && !video.isCurtained && !shown(video)
            leaks += exposed
            back += isBack ? 1 : 0
            Log.write("vt tabs \(round) delay=\(delay) pressed=\(pressed) exposedSamples=\(exposed) at=\(times.first ?? -1)-\(times.last ?? -1) returned=\(returned) gone=\(gone)ms clicks=\(start)->\(after) back=\(isBack)")
            start = after
            session?.end(nil)
            await wait(1)
        }
        mouse(.mouseMoved, home)
        Log.write("vt tabs \(leaks == 0 && start == first0 && back == 16 ? "PASS" : "FAIL") leaks=\(leaks) \(first0)->\(start) back=\(back)/16")
        Log.write("vt done tabs")
        NSApp.terminate(nil)
    }

    func testStall(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        func titles() async -> String {
            let list = (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:9333/json/list")!)).map { String(decoding: $0.0, as: UTF8.self) } ?? ""
            return list.range(of: "hits-[0-9]+", options: .regularExpression).map { String(list[$0]) } ?? "nil"
        }
        func click(_ point: CGPoint) async {
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                await wait(0.05)
            }
        }
        let home = ScreenSpace.mouse
        Settings.floatFrame = CGRect(x: 1487, y: 482, width: 889, height: 500)
        WebVideo.isStalled = true
        guard let video = await pinVideo(of: pid, settle: false) else { return Log.write("vt done no-video") }
        await wait(1)
        let early = video.accepted
        WebVideo.isStalled = false
        await wait(2.5)
        let appears = video.accepted > 0 && video.visible && !video.panel.isBlank
        Log.write("vt stall pick \(early == 0 && appears ? "PASS" : "FAIL") while=\(early) after=\(video.accepted) visible=\(video.visible) lag=\(Int(video.lag * 1000))ms")
        await wait(1)
        let quiet = video.received
        await wait(1)
        let early2 = video.received - quiet
        await wait(17)
        let late = video.received
        await wait(2)
        Log.write("vt stall still \(early2 > 0 && video.received > late ? "PASS" : "FAIL") first=\(early2) later=\(video.received - late) rate=\(video.capture.rate)")
        let frame = ScreenSpace.flip(video.panel.frame), point = CGPoint(x: frame.midX, y: frame.midY)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        await wait(1)
        let first = await titles()
        WebVideo.isStalled = true
        await wait(0.1)
        await click(point)
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 124, keyDown: down)?.post(tap: .cghidEventTap) }
        await wait(1)
        let held = await titles(), stays = !video.isCurtained && !video.panel.isBlank
        WebVideo.isStalled = false
        await wait(1)
        await click(point)
        await wait(0.6)
        let last = await titles()
        Log.write("vt stall input \(first == held && last != held && stays ? "PASS" : "FAIL") \(first)->\(held)->\(last) stays=\(stays)")
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: home, mouseButton: .left)?.post(tap: .cghidEventTap)
        session?.end(nil)
        await wait(1)
        Log.write("vt done stall")
        NSApp.terminate(nil)
    }

    func testNavigate(_ pid: pid_t) async {
        guard let video = await pinVideo(of: pid) else { return Log.write("vt done no-video") }
        let start = ProcessInfo.processInfo.systemUptime
        var exposed = 0, gone = -1
        let isNext = UserDefaults.standard.bool(forKey: "test-next"), home = ScreenSpace.mouse
        Log.write("vt tabs page \(video.target.address ?? "")")
        while ProcessInfo.processInfo.systemUptime - start < 12 {
            if !video.isCurtained, let surface = video.surface, let crop = video.crop, surface.isBlue(at: CGPoint(x: crop.midX, y: crop.midY)) { exposed += 1 }
            if gone < 0, video.isCurtained { gone = Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        let frame = ScreenSpace.flip(video.panel.frame), point = CGPoint(x: frame.midX, y: frame.midY)
        if !isNext {
            for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 124, keyDown: down)?.post(tap: .cghidEventTap) }
            try? await Task.sleep(nanoseconds: 500_000_000)
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: home, mouseButton: .left)?.post(tap: .cghidEventTap)
        }
        let list = (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:9333/json/list")!)).map { String(decoding: $0.0, as: UTF8.self) } ?? "hit?"
        let isHit = list.contains("hit"), isLive = !video.isCurtained && !video.panel.isBlank && video.visible
        let passed = isNext ? isLive && gone < 0 && list.contains("ep=2") : exposed == 0 && gone >= 0 && !isHit
        Log.write("vt tabs navigate \(passed ? "PASS" : "FAIL") next=\(isNext) exposed=\(exposed) gone=\(gone)ms hit=\(isHit) live=\(isLive) now=\(video.target.address ?? "")")
        session?.end(nil)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        Log.write("vt done navigate")
        NSApp.terminate(nil)
    }

    func testSmooth(_ pid: pid_t) async {
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        guard let video = await pinVideo(of: pid) else { return Log.write("vt done no-video") }
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let used = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        let start = now()
        var last = -1.0, bursts: [[Double]] = [], switches = 0, rate = video.capture.rate
        while now() - start < 20 {
            if video.capture.rate != rate { (rate, switches) = (video.capture.rate, switches + 1) }
            if let surface = video.panel.picture.contents as? IOSurface, let crop = video.crop {
                let edge = surface.darkEdge(in: crop)
                if edge >= 0, edge != last {
                    if let end = bursts.last?.last, now() - end < 0.5 { bursts[bursts.count - 1].append(now()) } else { bursts.append([now()]) }
                    last = edge
                }
            }
            try? await Task.sleep(nanoseconds: 3_000_000)
        }
        getrusage(RUSAGE_SELF, &usage)
        let total = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        for burst in bursts where burst.count > 3 {
            let gaps = zip(burst.dropFirst(), burst).map { Int(($0 - $1) * 1000) }
            Log.write("vt smooth pictures=\(burst.count) seconds=\(String(format: "%.2f", burst.last! - burst[0])) longest=\(gaps.max() ?? 0)ms over50=\(gaps.filter { $0 > 50 }.count)")
        }
        Log.write("vt smooth switches=\(switches) cpu=\(String(format: "%.1f", (total - used) / 20 * 100))")
        session?.end(nil)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        Log.write("vt done smooth")
        NSApp.terminate(nil)
    }

    func testStill(_ pid: pid_t) async {
        func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        let work = pid_t(UserDefaults.standard.integer(forKey: "test-work"))
        guard let still = WindowInfo.visible().last(where: { $0.pid == work }), let target = TargetWindow.find(still) else { return Log.write("vt done no-window") }
        pin(target)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        for name in ["still", "hidden-still"] {
            if name == "hidden-still" { toggleConcealed() }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let used = cpu(), start = ProcessInfo.processInfo.systemUptime
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            Log.write("vt perf \(name) cpu=\(String(format: "%.2f", (cpu() - used) / (ProcessInfo.processInfo.systemUptime - start) * 100)) rate=\((session as? PinSession)?.capture.rate ?? 0)")
        }
        session?.end(nil)
        Log.write("vt done still")
        NSApp.terminate(nil)
    }

    func testHeld(_ pid: pid_t) async {
        guard let panel = await pinVideo(of: pid)?.panel else { return Log.write("vt done no-video") }
        let start = ScreenSpace.mouse, frame = ScreenSpace.flip(panel.frame)
        let inside = CGPoint(x: frame.minX + 300, y: frame.minY + 200), outside = CGPoint(x: frame.maxX + 60, y: frame.maxY + 60)
        for index in 0..<30 {
            await Task.detached {
                func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
                func key(_ down: Bool, repeated: Bool = false) {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 7, keyDown: down)
                    event?.setIntegerValueField(.keyboardEventAutorepeat, value: repeated ? 1 : 0)
                    event?.post(tap: .cghidEventTap)
                }
                mouse(.mouseMoved, inside); usleep(300_000)
                mouse(.leftMouseDown, inside); usleep(40_000); mouse(.leftMouseUp, inside); usleep(400_000)
                mouse(.mouseMoved, outside)
                key(true)
                if index < 20 { usleep(450_000) } else { for _ in 0..<15 { usleep(30_000); key(true, repeated: true) } }
                key(false)
                usleep(350_000)
            }.value
        }
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: start, mouseButton: .left)?.post(tap: .cghidEventTap)
        session?.end(nil)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        Log.write("vt done held")
        NSApp.terminate(nil)
    }

    func testDaily(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let work = NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))
        func see() async -> WebVideo? {
            let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
            for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
            return WebVideo.at(probe, pid: pid)
        }
        func state(_ name: String) {
            let panel: NSPanel? = (session as? VideoSession)?.panel ?? (session as? PinSession)?.panel
            Log.write("vt \(name) shown=\((panel?.alphaValue ?? 0) > 0) passes=\(panel?.ignoresMouseEvents ?? true) blank=\((session as? VideoSession)?.panel.isBlank ?? false) frame=\(panel?.frame ?? .zero) window=\(target.bounds?.origin ?? .zero)")
        }
        guard let video = await see() else { return Log.write("vt done no-video") }
        pin(target, video: video)
        await wait(1)
        work?.activate(options: [])
        await wait(1.5)
        state("video")
        if let shots = UserDefaults.standard.string(forKey: "test-shots") {
            menu.show(menuState, below: menuAnchor)
            await wait(0.8)
            await capture(menu.panel.frame, to: "\(shots)/menu-video.png")
            menu.panel.dismiss()
            await wait(0.5)
        }
        toggleConcealed(); await wait(0.6); state("video-hidden"); await wait(3); state("video-still-hidden")
        toggleConcealed(); await wait(0.3); state("video-back")
        guard let panel = (session as? VideoSession)?.panel else { return Log.write("vt done no-session") }
        let place = CGRect(x: 1300, y: 500, width: 600, height: 600 * panel.ratio)
        panel.setFrame(place, display: true)
        panel.adjusted = true
        toggleConcealed(); await wait(0.3)
        session?.end(nil)
        await wait(1.5)
        target.bringToFront()
        await wait(1)
        guard let again = await see() else { return Log.write("vt done no-video-again") }
        pin(target, video: again)
        await wait(1)
        work?.activate(options: [])
        await wait(1)
        state("video-remembered")
        session?.end(nil)
        await wait(1.5)
        Settings.floatFrame = CGRect(x: 9000, y: 9000, width: 600, height: 340)
        target.bringToFront()
        await wait(1)
        guard let third = await see() else { return Log.write("vt done no-video-third") }
        pin(target, video: third)
        await wait(1)
        state("video-lost-screen")
        session?.end(nil)
        await wait(1.5)
        pin(target)
        work?.activate(options: [])
        await wait(1.5)
        state("whole")
        toggleConcealed(); await wait(0.6); state("whole-hidden")
        toggleConcealed(); await wait(0.6); state("whole-back")
        session?.end(nil)
        await wait(0.5)
        Settings.floatFrame = nil
        Log.write("vt done daily home=\(target.bounds == window.bounds)")
        NSApp.terminate(nil)
    }

    func testTyping(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        let windows = WindowInfo.visible().filter { $0.pid == pid }
        let work = NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))
        guard let last = windows.last, let target = TargetWindow.find(last) else { return Log.write("vt done no-window") }
        let peer = windows.count == 2 ? TargetWindow.find(windows[0]) : nil
        target.bringToFront()
        await wait(1)
        let probe = CGPoint(x: windows[windows.count - 1].bounds.minX + 400, y: last.bounds.minY + 400)
        for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
        guard let video = WebVideo.at(probe, pid: pid) else { return Log.write("vt done no-video") }
        pin(target, video: video)
        await wait(1)
        if let peer { peer.bringToFront() } else { work?.activate(options: []) }
        await wait(2)
        guard let panel = (session as? VideoSession)?.panel else { return Log.write("vt done no-session") }
        let start = ScreenSpace.mouse, frame = ScreenSpace.flip(panel.frame)
        let inside = CGPoint(x: frame.minX + 300, y: frame.minY + 200), outside = CGPoint(x: frame.maxX + 60, y: frame.maxY + 60)
        for (index, delay) in [0, 20, 50, 100].enumerated() {
            let letter = [CGKeyCode(11), 5, 34, 32][index]
            for _ in 1...10 {
                await Task.detached {
                    func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
                    mouse(.mouseMoved, inside); usleep(300_000)
                    mouse(.leftMouseDown, inside); usleep(40_000); mouse(.leftMouseUp, inside); usleep(400_000)
                    mouse(.mouseMoved, outside); usleep(UInt32(delay) * 1000)
                    for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: letter, keyDown: down)?.post(tap: .cghidEventTap); usleep(8_000) }
                    usleep(350_000)
                }.value
            }
            Log.write("vt typed delay=\(delay)ms letter=\(["b", "g", "i", "u"][index]) times=10")
        }
        for _ in 1...10 {
            await Task.detached {
                func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
                mouse(.mouseMoved, inside); usleep(300_000)
                mouse(.leftMouseDown, inside); usleep(40_000); mouse(.leftMouseUp, inside); usleep(400_000)
                mouse(.mouseMoved, outside)
                for letter in [CGKeyCode(40), 46, 38, 37] {
                    for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: letter, keyDown: down)?.post(tap: .cghidEventTap); usleep(12_000) }
                }
                usleep(350_000)
            }.value
        }
        Log.write("vt typed burst=kmjl times=10")
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: start, mouseButton: .left)?.post(tap: .cghidEventTap)
        session?.end(nil)
        await wait(1)
        Log.write("vt done typing")
        NSApp.terminate(nil)
    }

    func testExit(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let work = NSRunningApplication(processIdentifier: pid_t(UserDefaults.standard.integer(forKey: "test-work")))
        for round in 1...5 {
            target.bringToFront()
            await wait(0.8)
            target.setFullScreen(true)
            await wait(2.5)
            let probe = CGPoint(x: 500, y: 500)
            for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
            guard let video = WebVideo.at(probe, pid: pid) else { target.setFullScreen(false); return Log.write("vt done no-video") }
            pin(target, video: video)
            await wait(1.5)
            target.setFullScreen(false)
            await wait(0.05)
            work?.activate(options: [])
            var blank = 0.0, hidden = 0.0, last = Date()
            let began = last
            while Date().timeIntervalSince(began) < 3.5 {
                await wait(0.008)
                let now = Date(), step = now.timeIntervalSince(last)
                last = now
                guard let session = session as? VideoSession else { break }
                if !session.visible { hidden += step } else if session.panel.isBlank { blank += step }
            }
            let shown = (session as? VideoSession)?.visible ?? false
            session?.end(nil)
            await wait(1)
            Log.write("vt exit-\(round) blank=\(Int(blank * 1000))ms hidden=\(Int(hidden * 1000))ms shown=\(shown) home=\(target.bounds == window.bounds)")
        }
        Log.write("vt done exit")
        NSApp.terminate(nil)
    }

    func testPeer(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func see(_ window: WindowInfo) async -> WebVideo? {
            let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
            for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
            return WebVideo.at(probe, pid: pid)
        }
        let windows = WindowInfo.visible().filter { $0.pid == pid }
        guard windows.count == 2, let peer = TargetWindow.find(windows[0]), let target = TargetWindow.find(windows[1]) else { return Log.write("vt done windows=\(windows.count)") }
        target.bringToFront()
        await wait(1)
        guard let video = await see(windows[1]) else { return Log.write("vt done no-video") }
        let start = ScreenSpace.mouse
        func mouse(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
        func mark(_ name: String) { Log.write("vt mark \(name) ms=\(Int(Date().timeIntervalSince1970 * 1000)) front= key=\((session as? VideoSession)?.panel.isKeyWindow ?? false)") }
        func state(_ name: String) {
            let focus = TargetWindow.focused()?.id
            Log.write("vt \(name) focus=\(focus == peer.id ? "peer" : focus == target.id ? "VIDEO" : "other") visible=\((session as? VideoSession)?.visible ?? false) hidden=\(target.bounds?.origin != windows[1].bounds.origin)")
        }
        func press(_ code: CGKeyCode) async { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap); await wait(0.03) }; await wait(0.5) }
        pin(target, video: video)
        await wait(1)
        peer.bringToFront()
        await wait(3)
        state("watching")
        guard let panel = (session as? VideoSession)?.panel else { return Log.write("vt done no-session") }
        let frame = ScreenSpace.flip(panel.frame), inside = CGPoint(x: frame.minX + 300, y: frame.minY + 200)
        let outside = CGPoint(x: frame.maxX + 60, y: frame.maxY + 60)
        mark("peer-hover"); mouse(.mouseMoved, outside); await wait(0.3); mouse(.mouseMoved, inside); await wait(0.6); state("hover"); await wait(1.5); state("hover-later")
        if (session as? VideoSession)?.visible == true {
            mark("peer-click"); mouse(.leftMouseDown, inside); await wait(0.05); mouse(.leftMouseUp, inside); await wait(0.6); state("click"); await wait(1.5); state("click-later")
        }
        if (session as? VideoSession)?.visible == true {
            mark("peer-right"); await press(124); state("right")
            mark("peer-space"); await press(49); state("space")
            mark("peer-leave"); mouse(.mouseMoved, outside); await wait(0.5); state("leave")
            mark("peer-typed"); await press(0); state("typed")
            peer.setFullScreen(true); await wait(2.5); state("peer-full")
            mark("peer-full-hover"); mouse(.mouseMoved, inside); await wait(0.6); state("full-hover")
            mark("peer-full-click"); mouse(.leftMouseDown, inside); await wait(0.05); mouse(.leftMouseUp, inside); await wait(0.6); state("full-click"); Log.write("vt peer-shown-after-click=\(WindowInfo.visible().contains { $0.id == peer.id })")
            mark("peer-full-leave"); mouse(.mouseMoved, outside); await wait(0.5); state("full-leave")
            Log.write("vt peer-still-shown=\(WindowInfo.visible().contains { $0.id == peer.id })")
            peer.setFullScreen(false); await wait(2.5); state("left-full")
            NSRunningApplication.current.activate(options: []); NSApp.activate(ignoringOtherApps: true); await wait(1)
            mark("back-hover"); mouse(.mouseMoved, inside); await wait(0.5); mouse(.leftMouseDown, inside); await wait(0.05); mouse(.leftMouseUp, inside); await wait(0.5); mouse(.mouseMoved, outside); await wait(0.5)
            NSRunningApplication(processIdentifier: pid)?.activate(options: []); await wait(1.5); state("switched-back")
        }
        mark("peer-end"); mouse(.mouseMoved, start)
        session?.end(nil)
        await wait(1)
        Log.write("vt back-home=\(target.bounds == windows[1].bounds)")
        Log.write("vt done peer")
        NSApp.terminate(nil)
    }

    func testDrag(_ pid: pid_t) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let window = WindowInfo.visible().last(where: { $0.pid == pid }), let target = TargetWindow.find(window) else { return Log.write("vt done no-window") }
        let probe = CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400)
        for _ in 0..<5 { _ = WebVideo.at(probe, pid: pid); await wait(0.1) }
        guard let video = WebVideo.at(probe, pid: pid) else { return Log.write("vt done no-video") }
        let work = pid_t(UserDefaults.standard.integer(forKey: "test-work"))
        for mode in ["video", "window", "resize"] {
            pin(target, video: mode == "window" ? nil : video)
            await wait(1)
            NSRunningApplication(processIdentifier: work)?.activate(options: [])
            await wait(2)
            guard let panel: NSPanel = (session as? VideoSession)?.panel ?? (session as? PinSession)?.panel else { return Log.write("vt done no-session") }
            let frame = ScreenSpace.flip(panel.frame), id = CGWindowID(panel.windowNumber)
            let start = mode == "resize" ? CGPoint(x: frame.maxX - 20, y: frame.minY + 20) : CGPoint(x: frame.minX + 400, y: frame.minY + (mode == "video" ? 200 : 14))
            let lags = await Task.detached { () -> [Double] in
                func post(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
                post(.mouseMoved, start); usleep(300_000); post(.leftMouseDown, start); usleep(50_000)
                var lags: [Double] = []
                let began = Date()
                var next = 0.0
                while true {
                    let time = Date().timeIntervalSince(began)
                    if time > 4 { break }
                    if time >= next {
                        next += 1.0 / 120
                        post(.leftMouseDragged, CGPoint(x: start.x + 250 * (1 - cos(time * 3)), y: start.y + 60 * sin(time * 3)))
                    }
                    if time > 0.5, let now = ScreenSpace.bounds(of: id), let mouse = CGEvent(source: nil)?.location {
                        let across = mouse.x - start.x, up = (start.y - mouse.y) * frame.width / frame.height
                        lags.append(mode == "resize" ? abs(now.width - frame.width - max(across, up))
                            : hypot(now.minX - frame.minX - across, now.minY - frame.minY - mouse.y + start.y))
                    }
                    usleep(4_000)
                }
                post(.leftMouseUp, CGEvent(source: nil)?.location ?? start)
                return lags.sorted()
            }.value
            let jumps = lags.isEmpty ? [0] : [0.5, 0.9, 0.99].map { lags[Int(Double(lags.count - 1) * $0)] }
            await wait(1)
            Log.write("vt drag \(mode) samples=\(lags.count) lag50/90/99=\(jumps.map { Int($0) }) max=\(Int(lags.last ?? 0)) moved=\(frame.origin) -> \(ScreenSpace.flip(panel.frame).origin)")
            session?.end(nil)
            await wait(1)
            target.move(to: window.bounds.origin)
            await wait(0.5)
        }
        Log.write("vt done drag")
        NSApp.terminate(nil)
    }

    func testVideo(_ pid: pid_t, folder: String) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        _ = WebVideo.at(ScreenSpace.mouse, pid: pid)
        if let first = WindowInfo.visible().first(where: { $0.pid == pid }) {
            for _ in 0..<5 { _ = WebVideo.at(CGPoint(x: first.bounds.minX + 400, y: first.bounds.minY + 400), pid: pid); await wait(0.1) }
        }
        guard let window = WindowInfo.visible().first(where: { $0.pid == pid }), let target = TargetWindow.find(window),
              let video = WebVideo.at(CGPoint(x: window.bounds.minX + 400, y: window.bounds.minY + 400), pid: pid) else { return Log.write("vt done no-video") }
        let area = ScreenSpace.flip(window.bounds).insetBy(dx: -30, dy: -30)
        await capture(area, to: "\(folder)/1-before.png")
        await wait(1.8)
        let began = Date()
        pin(target, video: video)
        while Date().timeIntervalSince(began) < 5, let now = target.bounds, now.origin == window.bounds.origin { await wait(0.01) }
        Log.write("vt hiddenAfter=\(Int(Date().timeIntervalSince(began) * 1000))ms")
        await wait(1)
        func report(_ name: String, _ session: VideoSession) async {
            var changes = 0, last = 0
            for _ in 0..<40 {
                await wait(0.05)
                let hash = session.surface?.contentHash ?? 0
                if hash != last { changes += 1; last = hash }
            }
            Log.write("vt \(name) window=\(target.bounds?.origin ?? .zero) panel=\(ScreenSpace.flip(session.panel.frame)) visible=\(session.visible) changes=\(changes)/40 front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")")
        }
        guard let session = session as? VideoSession else { return Log.write("vt done no-session") }
        Log.write("vt expected home=\(window.bounds.origin) video=\(video.frame)")
        await report("picked", session)
        await capture(area, to: "\(folder)/2-hidden.png")
        if UserDefaults.standard.bool(forKey: "test-crash") { Log.write("vt done crash"); kill(getpid(), SIGKILL) }
        let work = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        work.isReleasedWhenClosed = false
        work.title = "FloatPeg 測試"
        let screen = NSScreen.screens[0].frame
        for (name, frame) in [("work-window", screen.insetBy(dx: 60, dy: 60)), ("zoomed", NSScreen.screens[0].visibleFrame), ("full-cover", screen)] {
            work.setFrame(frame, display: true)
            work.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
            await wait(3)
            await report(name, session)
        }
        work.setFrame(screen.insetBy(dx: 200, dy: 200), display: true)
        work.styleMask.insert(.resizable)
        work.collectionBehavior = [.fullScreenPrimary]
        NSApp.setActivationPolicy(.regular)
        for round in 1...2 {
            for step in ["in", "out"] {
                work.toggleFullScreen(nil)
                await wait(3)
                await report("space-\(step)-\(round)", session)
            }
        }
        NSApp.setActivationPolicy(.accessory)
        work.orderOut(nil)
        session.videoReturned()
        await wait(1.5)
        await report("clicked", session)
        await capture(area, to: "\(folder)/3-clicked.png")
        work.setFrame(CGRect(x: 1700, y: 200, width: 400, height: 300), display: true)
        work.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        await wait(2)
        await report("switched-away", session)
        target.bringToFront()
        await wait(1.5)
        await report("chrome-activated", session)
        NSApp.activate(ignoringOtherApps: true)
        await wait(2)
        session.videoClosed()
        await wait(1)
        Log.write("vt closed window=\(target.bounds?.origin ?? .zero) saved=\(UserDefaults.standard.array(forKey: "hiddenWindowsInTests") != nil)")
        work.orderOut(nil)
        Log.write("vt done hidden")
        NSApp.terminate(nil)
    }
}

extension IOSurface {
    func isBlue(at place: CGPoint) -> Bool {
        guard lock(options: .readOnly, seed: nil) == 0 else { return false }
        defer { unlock(options: .readOnly, seed: nil) }
        let pixel = baseAddress.loadUnaligned(fromByteOffset: Int(place.y * CGFloat(height)) * bytesPerRow + Int(place.x * CGFloat(width)) * 4, as: UInt32.self)
        return pixel & 0xFF > 200 && pixel >> 8 & 0xFF < 60 && pixel >> 16 & 0xFF < 60
    }

    func darkEdge(in crop: CGRect) -> Double {
        guard lock(options: .readOnly, seed: nil) == 0 else { return -1 }
        defer { unlock(options: .readOnly, seed: nil) }
        let line = baseAddress + Int((crop.minY + crop.height * 0.48) * CGFloat(height)) * bytesPerRow
        return (Int(crop.minX * CGFloat(width))..<Int(crop.maxX * CGFloat(width))).first {
            line.loadUnaligned(fromByteOffset: $0 * bytesPerElement, as: UInt32.self) >> 8 & 0xFF < 100
        }.map(Double.init) ?? -1
    }

    var redEdge: Double {
        guard lock(options: .readOnly, seed: nil) == 0 else { return -1 }
        defer { unlock(options: .readOnly, seed: nil) }
        let line = baseAddress + height * 3 / 4 * bytesPerRow
        let edge = (0..<width).first {
            let pixel = line.loadUnaligned(fromByteOffset: $0 * bytesPerElement, as: UInt32.self)
            return pixel >> 16 & 0xFF > 180 && pixel >> 8 & 0xFF < 90 && pixel & 0xFF < 90
        }
        return edge.map { Double($0) / Double(width) * 700 / 640 } ?? -1
    }
}

final class ScreenEye: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "floatpeg.eye")
    private(set) var frames = 0
    private(set) var black: [Int] = []
    private var began = 0.0

    func start() { (frames, black, began) = (0, [], ProcessInfo.processInfo.systemUptime) }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let pixels = buffer.imageBuffer, let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue() else { return }
        frames += 1
        if unsafeBitCast(surface, to: IOSurface.self).isBlack(in: CGRect(x: 0, y: 0, width: 1, height: 1)) { black.append(Int((ProcessInfo.processInfo.systemUptime - began) * 1000)) }
    }
}
final class ScreenFilm: NSObject, SCStreamOutput {
    private let folder: String
    private var stream: SCStream?
    private var pictures: [(Double, CGImage)] = []
    private let context = CIContext()

    init(folder: String) { self.folder = folder }

    func start() async {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first else { return }
        let configuration = SCStreamConfiguration()
        configuration.width = 640
        configuration.height = 360
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: nil)
        try? stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film"))
        try? await stream.startCapture()
        self.stream = stream
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let pixels = buffer.imageBuffer, pictures.count < 150 else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        if let picture = context.createCGImage(image, from: image.extent) { pictures.append((buffer.presentationTimeStamp.seconds, picture)) }
    }

    func finish() async {
        try? await stream?.stopCapture()
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for (index, picture) in pictures.enumerated() {
            let name = String(format: "%03d-%04d.png", index, Int((picture.0 - pictures[0].0) * 1000))
            try? NSBitmapImageRep(cgImage: picture.1).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name)"))
        }
    }
}
#endif
