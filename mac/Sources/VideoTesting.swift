#if TESTING
import AppKit

extension AppDelegate {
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
        session.videoClicked()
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
        Log.write("vt closed window=\(target.bounds?.origin ?? .zero) saved=\(UserDefaults.standard.array(forKey: "hiddenWindow") != nil)")
        work.orderOut(nil)
        Log.write("vt done hidden")
        NSApp.terminate(nil)
    }
}
#endif
