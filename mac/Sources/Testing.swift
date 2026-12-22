#if TESTING
import AppKit
import ScreenCaptureKit

extension AppDelegate {
    func runTests() {
        let defaults = UserDefaults.standard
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
        if defaults.bool(forKey: "test-relaunch") {
            guard let chromium = ChromiumApp(app) else { return Log.write("test-relaunch not chromium") }
            return relaunch(chromium)
        }
        guard let window = WindowInfo.visible().first(where: { $0.pid == pid }),
              let target = TargetWindow.find(window) else { return Log.write("test-pin no window") }
        pin(target)
        testTimer(1, repeats: true) { [weak self] in self?.session?.logState() }
        if defaults.bool(forKey: "test-mouse") { testMouse() }
        if let folder = defaults.string(forKey: "test-mirror") {
            testTimer(2.5) { [self] in
                guard let session, let surface = session.surface else { return }
                let frame = session.panel.frame, radius = surface.cornerRadius(pointWidth: frame.width)
                BorderPanel.flash(around: frame, cornerRadius: radius)
                Task { await capture(frame.insetBy(dx: -30, dy: -30), to: "\(folder)/ui-flash.png"); Log.write("test-flash radius=\(radius)") }
            }
            testTimer(4) { [self] in
                guard let frame = session?.panel.frame else { return }
                Task { await capture(frame.insetBy(dx: -30, dy: -30), to: "\(folder)/ui-mirror.png"); Log.write("test-mirror done") }
            }
        }
        if defaults.bool(forKey: "test-dialog") { testTimer(4) { [weak self] in self?.testDialog() } }
        if defaults.bool(forKey: "test-input") {
            testTimer(5) { [weak self] in self?.session?.testScroll() }
        }
    }

    private func testMouse() {
        Task {
            try? await Task.sleep(nanoseconds: 4_900_000_000)
            let moves: [(CGFloat, CGFloat)] = [(320, 0), (0, 360), (-384, -288), (336, 252), (-272, -100)]
            for (index, steps) in [144, 24, 24, 24, 24, 24].enumerated() {
                guard let session else { return Log.write("test-mouse no session") }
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
            guard let session else { return }
            let point = CGPoint(x: session.bounds.midX, y: session.bounds.midY)
            for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { mouse(type, point) }
            try? await Task.sleep(nanoseconds: 700_000_000)
            Log.write("test-mouse click handedOver=\(!session.mirroring)")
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

    private func capture(_ frame: CGRect, to path: String) async {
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
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -300, wheel2: 0, wheel3: 0) else { return }
        event.location = CGPoint(x: bounds.midX, y: bounds.midY)
        for sign in [Int64(-1), 1] {
            DispatchQueue.main.asyncAfter(deadline: .now() + (sign < 0 ? 0 : 1.5)) { [self] in
                let before = surface?.contentHash
                let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(sign * 300), wheel2: 0, wheel3: 0)
                wheel?.location = event.location
                wheel?.post(tap: .cghidEventTap)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [self] in
                    Log.write("test-scroll sign=\(sign) moved=\(surface?.contentHash != before)")
                }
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

private extension IOSurface {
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
