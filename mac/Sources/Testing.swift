#if TESTING
import AppKit
import ScreenCaptureKit

extension AppDelegate {
    func runTests() {
        let defaults = UserDefaults.standard
        Settings.floatFrame = nil
        if let folder = defaults.string(forKey: "test-ui") { testInterface(folder) }
        if defaults.bool(forKey: "test-confirm") {
            Settings.screenConfirmed = false
            ScreenConfirmation.request()
            for delay in [3.0, 8.0] {
                testTimer(delay) { Log.write("test-confirm after=\(delay) prompting=\(ScreenConfirmation.isPrompting) confirmed=\(Settings.screenConfirmed)") }
            }
        }
        let pid = pid_t(defaults.integer(forKey: "test-pin"))
        guard pid > 0, let app = NSRunningApplication(processIdentifier: pid) else { return }
        if defaults.bool(forKey: "test-pick") { return testPick(pid) }
        if let folder = defaults.string(forKey: "test-full") { Task { await testFull(pid, folder: folder) }; return }
        if defaults.bool(forKey: "test-reselect") { Task { await testReselect(pid) }; return }
        if defaults.bool(forKey: "test-hold") { Task { await testHold(pid) }; return }
        if defaults.bool(forKey: "test-cover") { Task { await testCover(pid) }; return }
        if defaults.bool(forKey: "test-uncover") { Task { await testUncover(pid) }; return }
        if defaults.bool(forKey: "test-pace") { Task { await testPace(pid) }; return }
        if defaults.bool(forKey: "test-early") { Task { await testEarly(pid) }; return }
        if defaults.bool(forKey: "test-smooth") { Task { await testSmooth(pid) }; return }
        if defaults.bool(forKey: "test-tabs") { Task { await testTabs(pid) }; return }
        if defaults.bool(forKey: "test-stall") { Task { await testStall(pid) }; return }
        if defaults.bool(forKey: "test-navigate") { Task { await testNavigate(pid) }; return }
        if defaults.bool(forKey: "test-start") { Task { await testStart(pid) }; return }
        if defaults.bool(forKey: "test-setup") { Task { await testSetup(pid) }; return }
        if defaults.bool(forKey: "test-still") { Task { await testStill(pid) }; return }
        if defaults.bool(forKey: "test-held") { Task { await testHeld(pid) }; return }
        if defaults.bool(forKey: "test-daily") { Task { await testDaily(pid) }; return }
        if defaults.bool(forKey: "test-typing") { Task { await testTyping(pid) }; return }
        if defaults.bool(forKey: "test-exit") { Task { await testExit(pid) }; return }
        if defaults.bool(forKey: "test-peer") { Task { await testPeer(pid) }; return }
        if defaults.bool(forKey: "test-drag") { Task { await testDrag(pid) }; return }
        if let folder = defaults.string(forKey: "test-controls") { Task { await testControls(pid, folder: folder) }; return }
        if let folder = defaults.string(forKey: "test-video") { Task { await testVideo(pid, folder: folder) }; return }
        if defaults.bool(forKey: "test-relaunch") {
            guard let chromium = ChromiumApp(app) else { return Log.write("test-relaunch not chromium") }
            return relaunch(chromium)
        }
        guard let window = WindowInfo.visible().first(where: { $0.pid == pid }),
              let target = TargetWindow.find(window) else { return Log.write("test-pin no window") }
        pin(target)
        testTimer(1, repeats: true) { [weak self] in (self?.session as? PinSession)?.logState() }
        if defaults.bool(forKey: "test-mouse") { testMouse() }
        let clicks = defaults.integer(forKey: "test-clicks")
        if clicks > 0 { testClicks(clicks) }
        if defaults.bool(forKey: "test-overlap") { testTimer(2) { [weak self] in self?.testOverlap() } }
        if let folder = defaults.string(forKey: "test-mirror") {
            testTimer(2.5) { [self] in
                guard let session = session as? PinSession, let surface = session.surface else { return }
                let frame = session.panel.frame, radius = surface.cornerRadius(pointWidth: frame.width)
                BorderPanel.flash(around: frame, cornerRadius: radius)
                Task { await capture(frame.insetBy(dx: -30, dy: -30), to: "\(folder)/ui-flash.png"); Log.write("test-flash radius=\(radius)") }
            }
            testTimer(4) { [self] in
                guard let frame = (session as? PinSession)?.panel.frame else { return }
                Task { await capture(frame.insetBy(dx: -30, dy: -30), to: "\(folder)/ui-mirror.png"); Log.write("test-mirror done") }
            }
        }
        if defaults.bool(forKey: "test-dialog") { testTimer(4) { [weak self] in self?.testDialog() } }
        if defaults.bool(forKey: "test-input") {
            testTimer(5) { [weak self] in (self?.session as? PinSession)?.testScroll() }
        }
    }

    private func testMouse() {
        Task {
            try? await Task.sleep(nanoseconds: 4_900_000_000)
            let moves: [(CGFloat, CGFloat)] = [(320, 0), (0, 360), (-384, -288), (336, 252), (-272, -100)]
            for (index, steps) in [144, 24, 24, 24, 24, 24].enumerated() {
                guard let session = session as? PinSession else { return Log.write("test-mouse no session") }
                let panel: MirrorPanel = session.panel, move = moves[index % moves.count], window = CGWindowID(panel.windowNumber)
                let start = CGPoint(x: session.bounds.midX, y: session.bounds.minY + 14), origin = session.bounds.origin
                mouse(.mouseMoved, start)
                try? await Task.sleep(nanoseconds: 150_000_000)
                let mirrored = session.mirroring, began = Date()
                let peak = await Task.detached { Self.drag(window, from: start, by: move, steps: steps) }.value
                let elapsed = Int(Date().timeIntervalSince(began) * 1000)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                let real = session.target.bounds?.origin ?? .zero, shown = ScreenSpace.flip(panel.frame).origin
                let error = hypot(real.x - origin.x - move.0, real.y - origin.y - move.1)
                Log.write("test-mouse steps=\(steps) ms=\(elapsed) mirroredBefore=\(mirrored) peakLag=\(Int(peak)) landingError=\(Int(error)) panelOffset=\(Int(hypot(real.x - shown.x, real.y - shown.y))) front=\(frontApp) mirroring=\(session.mirroring)")
            }
            guard let session = session as? PinSession else { return }
            let point = CGPoint(x: session.bounds.midX, y: session.bounds.midY)
            for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { mouse(type, point) }
            try? await Task.sleep(nanoseconds: 700_000_000)
            Log.write("test-mouse click handedOver=\(!session.mirroring)")
        }
    }

    private func testClicks(_ count: Int) {
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            for index in 1...count {
                guard let session = session as? PinSession else { return }
                let away = CGPoint(x: session.bounds.minX - 100, y: session.bounds.midY)
                let x = UserDefaults.standard.double(forKey: "test-x"), y = UserDefaults.standard.double(forKey: "test-y")
                let center = CGPoint(x: session.bounds.minX + (x > 0 ? x : session.bounds.width / 2),
                                     y: session.bounds.minY + (y > 0 ? y : session.bounds.height / 2))
                for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { mouse(type, away) }
                try? await Task.sleep(nanoseconds: 700_000_000)
                Log.write("test-click \(index) mirrored=\(session.mirroring)")
                for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { mouse(type, center) }
                let clicked = Date()
                while !menuIsOpen(session.target.pid), Date().timeIntervalSince(clicked) < 3 {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                let elapsed = Int(Date().timeIntervalSince(clicked) * 1000)
                Log.write("test-click \(index) menuOpened=\(menuIsOpen(session.target.pid)) ms=\(elapsed)")
                if let folder = UserDefaults.standard.string(forKey: "test-shots") {
                    await capture(ScreenSpace.flip(session.bounds), to: "\(folder)/click-\(index).png")
                }
                for down in [true, false] {
                    CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap)
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            Log.write("test-click done")
        }
    }

    private func menuIsOpen(_ pid: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid
                && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }
    }

    private nonisolated static func drag(_ window: CGWindowID, from start: CGPoint, by move: (CGFloat, CGFloat), steps: Int) -> CGFloat {
        func post(_ type: CGEventType, _ progress: CGFloat) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: start.x + move.0 * progress, y: start.y + move.1 * progress), mouseButton: .left)?.post(tap: .cghidEventTap)
        }
        func origin() -> CGPoint? {
            var id = UnsafeRawPointer(bitPattern: UInt(window))
            guard let ids = CFArrayCreate(nil, &id, 1, nil),
                  let info = (CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]])?.first,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: raw)?.origin
        }
        guard let first = origin() else { return -1 }
        var peak: CGFloat = 0
        post(.leftMouseDown, 0)
        usleep(30_000)
        for step in 1...steps {
            let next = Date().addingTimeInterval(0.00833)
            post(.leftMouseDragged, CGFloat(step) / CGFloat(steps))
            while Date() < next {
                guard let cursor = CGEvent(source: nil)?.location, let shown = origin() else { continue }
                peak = max(peak, hypot(cursor.x - start.x - shown.x + first.x, cursor.y - start.y - shown.y + first.y))
                usleep(1000)
            }
        }
        post(.leftMouseUp, 1)
        return peak
    }

    private func mouse(_ type: CGEventType, _ point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    private var frontApp: String { NSWorkspace.shared.frontmostApplication?.localizedName ?? "?" }

    private func testDialog() {
        let before = frontApp
        testTimer(1.5) {
            Self.buttons(in: NSApp.modalWindow?.contentView).first { $0.title == L("common.cancel") }?.performClick(nil)
        }
        testTimer(2.6) { [self] in Log.write("test-dialog focusRestored=\(frontApp == before) pinned=\(session != nil)") }
        confirmRelaunch()
    }

    private func testTimer(_ delay: TimeInterval, repeats: Bool = false, _ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: repeats) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func buttons(in view: NSView?) -> [NSButton] {
        guard let view else { return [] }
        return view.subviews.flatMap { [$0 as? NSButton].compactMap { $0 } + buttons(in: $0) }
    }

    private func testInterface(_ folder: String) {
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            menu.show(menuState, below: menuAnchor)
            for _ in 0..<4 { key(125, in: menu.panel) }
            try? await Task.sleep(nanoseconds: 600_000_000)
            await capture(menu.panel.frame, to: "\(folder)/ui-menu.png")
            key(53, in: menu.panel)
            Log.write("test-ui menuClosedByEscape=\(!menu.isPresented)")
            settings.present()
            try? await Task.sleep(nanoseconds: 600_000_000)
            await capture(settings.window.frame.insetBy(dx: -24, dy: -24), to: "\(folder)/ui-settings.png")
            testShortcut()
            await testLanguage(folder)
            settings.window.close()
            onboarding.window.present()
            onboarding.update(.init(accessibility: true, screen: true))
            try? await Task.sleep(nanoseconds: 600_000_000)
            await capture(onboarding.window.frame.insetBy(dx: -24, dy: -24), to: "\(folder)/ui-onboarding.png")
            onboarding.window.close()
            Toast.show(L("mirror.blocked"), in: CGRect(x: 600, y: 600, width: 600, height: 400))
            try? await Task.sleep(nanoseconds: 400_000_000)
            await capture(CGRect(x: 700, y: 740, width: 400, height: 120), to: "\(folder)/ui-toast.png")
            Log.write("test-ui done")
        }
    }

    func testOverlap() {
        settings.present()
        testTimer(1.5) { [self] in
            guard let session = session as? PinSession else { return }
            let window = settings.window
            Log.write("test-overlap settings=\(window.level.rawValue) mirror=\(session.panel.level.rawValue) mirroring=\(session.mirroring) overlaps=\(window.frame.intersects(session.panel.frame)) front=\(NSWindow.windowNumber(at: CGPoint(x: window.frame.midX, y: window.frame.midY), belowWindowWithWindowNumber: 0) == window.windowNumber)")
            window.close()
        }
    }

    private func testLanguage(_ folder: String) async {
        let original = Settings.language
        settings.language.performClick(nil)
        try? await Task.sleep(nanoseconds: 600_000_000)
        await capture(settings.window.frame.insetBy(dx: -24, dy: -110), to: "\(folder)/ui-language.png")
        let level = settings.window.level.rawValue
        key(53, in: settings.language.panel)
        try? await Task.sleep(nanoseconds: 400_000_000)
        let escaped = !settings.language.panel.isVisible && settings.window.isKeyWindow
        settings.language.performClick(nil)
        settings.window.makeKey()
        let dismissed = !settings.language.panel.isVisible
        try? await Task.sleep(nanoseconds: 400_000_000)
        settings.language.performClick(nil)
        for _ in 0..<4 { key(125, in: settings.language.panel) }
        key(36, in: settings.language.panel)
        let changed = Settings.language == "en" && settings.language.title == "English" && settings.window.isVisible
        try? await Task.sleep(nanoseconds: 600_000_000)
        await capture(settings.window.frame.insetBy(dx: -24, dy: -24), to: "\(folder)/ui-language-changed.png")
        settings.language.onSelect?(original)
        Log.write("test-ui language level=\(level) escaped=\(escaped) dismissedOutside=\(dismissed) changed=\(changed) restored=\(Settings.language == original)")
    }

    private func testShortcut() {
        let buttons = Self.buttons(in: settings.window.contentView)
        let recorder = buttons.compactMap { $0 as? ShortcutButton }.first
        recorder?.performClick(nil)
        recorder?.keyDown(with: event(16, "y", [.control, .option, .shift]))
        let changed = Settings.pinShortcut.label
        recorder?.performClick(nil)
        recorder?.keyDown(with: event(35, "p", [.control, .option]))
        let duplicateRejected = Settings.pinShortcut.label == changed
        buttons.first { $0.title == L("settings.reset") }?.performClick(nil)
        Log.write("test-ui shortcut=\(changed) duplicateRejected=\(duplicateRejected) reset=\(Settings.pinShortcut.label)")
    }

    private func key(_ code: UInt16, in window: NSWindow) { window.keyDown(with: event(code, "", [])) }

    private func event(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    func capture(_ frame: CGRect, to path: String) async {
        guard let content = try? await SCShareableContent.current,
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { return }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = ScreenSpace.flip(frame)
        configuration.width = Int(frame.width)
        configuration.height = Int(frame.height)
        guard let image = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration) else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private func testPick(_ pid: pid_t) {
        guard let window = WindowInfo.visible().first(where: { $0.pid == pid }) else { return }
        let point = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        startPicking()
        for (index, type) in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(index) * 0.1) {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [self] in
            Log.write("test-pick matched=\(session?.target.id == window.id) closed=\(picker == nil)")
        }
    }
}

extension PinSession {
    func logState() {
        let hash = surface?.contentHash ?? 0
        Log.write("mirroring=\(mirroring) changed=\(hash != Self.lastHash) covered=\(target.coverage.rawValue)")
        Self.lastHash = hash
    }

    private static var lastHash = 0

    func testScroll() {
        Task {
            for index in 0..<11 {
                let amount: Int32 = index < 6 ? 148 : -148
                let before = surface?.contentHash
                let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)
                wheel?.location = CGPoint(x: bounds.midX, y: bounds.midY)
                wheel?.post(tap: .cghidEventTap)
                try? await Task.sleep(nanoseconds: 700_000_000)
                Log.write("test-scroll \(index) amount=\(amount) moved=\(surface?.contentHash != before) mirroring=\(mirroring)")
            }
        }
    }
}

extension TargetWindow {
    enum Coverage: String { case none, partial, full }

    var coverage: Coverage {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]],
              let index = list.firstIndex(where: { $0[kCGWindowNumber as String] as? CGWindowID == id }),
              let bounds else { return .none }
        let above = list[..<index].compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: raw), rect.intersects(bounds) else { return nil }
            return rect
        }
        if above.contains(where: { $0.contains(bounds) }) { return .full }
        return above.isEmpty ? .none : .partial
    }
}

extension IOSurface {
    var contentHash: Int {
        lock(options: .readOnly, seed: nil)
        defer { unlock(options: .readOnly, seed: nil) }
        var hasher = Hasher()
        for row in stride(from: 0, to: height, by: 4) {
            hasher.combine(bytes: UnsafeRawBufferPointer(start: baseAddress + row * bytesPerRow, count: width * 4))
        }
        return hasher.finalize()
    }
}
#endif
