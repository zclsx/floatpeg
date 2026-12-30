import AppKit

@main @MainActor
struct OnboardingTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if let name = ProcessInfo.processInfo.environment["PREVIEW_APPEARANCE"] {
            app.appearance = NSAppearance(named: NSAppearance.Name(name))
        }
        Task { @MainActor in
            checkInstallation()
            checkPlacement()
            await exerciseGuide()
            app.terminate(nil)
        }
        app.run()
    }

    static func checkInstallation() {
        for path in ["/Volumes/FloatPeg Installer/FloatPeg.app",
                     "/private/var/folders/ab/test/T/AppTranslocation/123/d/FloatPeg.app"] {
            let notice = OnboardingWindow.installationNotice(for: URL(fileURLWithPath: path), isReadOnly: { _ in true })!
            precondition(notice.informativeText == L("onboarding.install"))
            precondition(notice.informativeText != "onboarding.install")
            precondition(notice.buttons.map(\.title) == [L("menu.quit")])
        }
        for path in ["/Applications/FloatPeg.app", "/Users/me/Applications/FloatPeg.app",
                     "/Users/me/Volumes/FloatPeg.app", "/tmp/AppTranslocationBackup/FloatPeg.app"] {
            precondition(OnboardingWindow.installationNotice(for: URL(fileURLWithPath: path), isReadOnly: { _ in true }) == nil)
        }
        let external = URL(fileURLWithPath: "/Volumes/External/FloatPeg.app")
        precondition(OnboardingWindow.installationNotice(for: external, isReadOnly: { _ in false }) == nil)
        if let mounted = ProcessInfo.processInfo.environment["MOUNTED_APP"] {
            precondition(OnboardingWindow.installationNotice(for: URL(fileURLWithPath: mounted)) != nil)
            print("PASS: install notice for a real disk image")
        }
        print("PASS: install notice for disk images and translocated apps, writable drives and normal paths unaffected")
    }

    static func checkPlacement() {
        let size = CGSize(width: 320, height: 180)
        let screen = CGRect(x: -1440, y: 140, width: 1440, height: 860)
        let windows = [
            CGRect(x: -1360, y: 290, width: 760, height: 680),
            CGRect(x: -830, y: 180, width: 820, height: 660),
            CGRect(x: -1250, y: 440, width: 1100, height: 540),
            CGRect(x: -1250, y: 140, width: 1100, height: 560),
            screen
        ]
        for rect in windows {
            let point = PermissionCard.origin(for: size, beside: rect, in: screen)
            let card = CGRect(origin: point, size: size)
            precondition(screen.contains(card))
            precondition(rect == screen ? card.maxX < screen.midX : !card.intersects(rect))
        }
    }

    static func exerciseGuide() async {
        var status = Permissions.Status(confirmed: true)
        var requests: [Permissions.Step] = []
        var prompts: [Bool] = []
        var target: CGRect?
        var screenActions: [String] = []
        let guide = OnboardingWindow(read: { status }, settingsFrame: { target }, request: { step, prompt in
            requests.append(step)
            prompts.append(prompt)
            if step == .screen {
                Permissions.request(.screen, usePrompt: prompt, openSettings: { pane in
                    screenActions.append(pane)
                    return true
                }, requestScreen: {
                    screenActions.append("prompt")
                    return false
                })
            }
        })
        let window = guide.window
        target = window.frame
        func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
        let controls = views(window.contentView!)
        let buttons = controls.compactMap { $0 as? NSButton }
        let start = buttons.first { $0.keyEquivalent == "\r" }!
        func wait(_ seconds: Double = 1.2) async { try? await Task.sleep(for: .seconds(seconds)) }
        func hasStatus(_ key: String, _ arguments: CVarArg...) -> Bool {
            controls.compactMap { $0 as? NSTextField }.contains { $0.stringValue == String(format: L(key), arguments: arguments) }
        }
        func snapshot(_ name: String, of panel: NSWindow? = nil) async {
            guard let folder = ProcessInfo.processInfo.environment["PREVIEWS"] else { return }
            await wait(0.3)
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", String((panel ?? window).windowNumber), "\(folder)/\(name).png"]
            try! capture.run()
            capture.waitUntilExit()
            precondition(capture.terminationStatus == 0)
        }

        if ProcessInfo.processInfo.environment["PREVIEWS"] != nil {
            let notice = OnboardingWindow.installationNotice(for: URL(fileURLWithPath: "/Volumes/Demo/FloatPeg.app"), isReadOnly: { _ in true })!
            notice.layout()
            notice.window.center()
            notice.window.orderFront(nil)
            await snapshot("install", of: notice.window)
            notice.window.orderOut(nil)
        }
        guide.present()
        await wait()
        precondition(requests.isEmpty && window.isVisible && start.title == L("onboarding.start"))
        await snapshot("start")
        start.performClick(nil)
        await wait()
        precondition(requests == [.accessibility] && hasStatus("onboarding.enable"))
        await snapshot("accessibility")
        let card = NSApp.windows.compactMap { $0 as? PermissionCard }.first!
        precondition(card.isVisible && !card.isKeyWindow)
        let source = views(card.contentView!).compactMap { $0 as? PermissionDragView }.first!
        let item = source.draggingItem(at: .zero)
        let board = NSPasteboard.withUniqueName()
        precondition(board.writeObjects([item.item as! NSPasteboardWriting]))
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        precondition(files?.map(\.standardizedFileURL) == [Bundle.main.bundleURL.standardizedFileURL])
        board.releaseGlobally()
        await snapshot("drag-accessibility", of: card)
        let origin = card.frame.origin
        let screen = window.screen!.visibleFrame
        target = CGRect(x: screen.minX + 16, y: screen.minY + 24, width: 380, height: 380)
        await wait(0.55)
        precondition(card.isVisible && card.frame.origin != origin)
        let hiddenSince = Date()
        target = nil
        await wait(0.55)
        precondition(!card.isVisible)
        await wait(10.5)
        precondition(!card.isVisible)
        let absence = Date().timeIntervalSince(hiddenSince)
        target = window.frame
        let restored = Date()
        while !card.isVisible && Date().timeIntervalSince(restored) < 2 { await wait(0.05) }
        precondition(absence > 10 && card.isVisible && requests == [.accessibility],
                     "absent=\(absence) visible=\(card.isVisible) guide=\(window.isVisible) requests=\(requests)")
        print("PASS: card returned in \(Date().timeIntervalSince(restored))s after \(absence)s without another request")
        status.accessibility = true
        await wait()
        precondition(requests == [.accessibility, .screen] && hasStatus("onboarding.granted"))
        await snapshot("screen")
        await snapshot("drag-screen", of: card)
        precondition(views(card.contentView!).compactMap { $0 as? NSTextField }.contains { $0.stringValue == L("onboarding.screen") })
        await wait()
        precondition(requests.count == 2 && prompts == [false, false])
        status.screen = true
        await wait()
        precondition(window.isVisible && requests.count == 2 && start.title == L("onboarding.finish"))
        precondition(hasStatus("onboarding.ready", Settings.pinShortcut.label))
        precondition(!card.isVisible)
        await snapshot("done")
        start.performClick(nil)
        precondition(!window.isVisible && requests.count == 2)
        guide.present()
        precondition(!window.isVisible && requests.count == 2)

        status = .init(accessibility: true, screen: false, confirmed: true)
        guide.present()
        precondition(start.title == L("onboarding.start"))
        start.performClick(nil)
        precondition(requests.count == 3 && requests.last == .screen && prompts.last == false)
        start.performClick(nil)
        precondition(requests.last == .screen && prompts == [false, false, false, false])
        window.close()
        precondition(!card.isVisible)
        status = .init(accessibility: false, screen: true, confirmed: true)
        guide.present()
        start.performClick(nil)
        precondition(requests.count == 5 && requests.last == .accessibility)
        status.accessibility = true
        await wait()
        precondition(window.isVisible && requests.count == 5 && start.title == L("onboarding.finish"))
        window.close()

        status = .init(accessibility: false, screen: false, confirmed: true)
        guide.present()
        start.performClick(nil)
        window.close()
        status.accessibility = true
        await wait()
        precondition(requests.count == 6 && requests.last == .accessibility)
        guide.present()
        await wait()
        precondition(requests.count == 6 && window.isVisible && start.title == L("onboarding.start"))
        start.performClick(nil)
        precondition(requests.count == 7 && requests.last == .screen)
        status.accessibility = false
        await wait()
        precondition(requests.count == 7 && start.title == L("onboarding.start"))
        status.accessibility = true
        start.performClick(nil)
        precondition(requests.count == 8 && requests.last == .screen)
        window.close()
        status.screen = true
        await wait()
        precondition(requests.count == 8 && !window.isVisible)
        status = .init(accessibility: true)
        guide.present()
        start.performClick(nil)
        status.screen = true
        await wait()
        precondition(requests.count == 9 && start.title == L("onboarding.continue"))
        precondition(!card.isVisible)
        await snapshot("confirmation")
        start.performClick(nil)
        precondition(requests.count == 10 && requests.last == .confirmation && hasStatus("onboarding.confirm"))
        await wait()
        precondition(requests.count == 10 && window.isVisible)
        status.confirmed = true
        await wait()
        precondition(requests.count == 10 && start.title == L("onboarding.finish"))
        window.close()
        guide.present()
        precondition(!window.isVisible)
        status = .init()
        guide.present()
        start.performClick(nil)
        precondition(card.isVisible)
        views(card.contentView!).compactMap { $0 as? NSButton }.first!.performClick(nil)
        await wait(0.5)
        precondition(!card.isVisible && !status.accessibility)
        start.performClick(nil)
        precondition(card.isVisible)
        let fallback = views(window.contentView!).compactMap { $0 as? NSButton }.first { $0.title == L("onboarding.prompt") }!
        fallback.performClick(nil)
        precondition(card.isVisible && prompts.last == true && requests.last == .accessibility)
        status.accessibility = true
        await wait()
        precondition(card.isVisible && prompts.last == false && requests.last == .screen)
        precondition(screenActions.allSatisfy { $0 == "Privacy_ScreenCapture" })
        for attempt in 1...2 {
            target = nil
            await wait(0.4)
            precondition(!card.isVisible)
            screenActions.removeAll()
            fallback.performClick(nil)
            precondition(prompts.last == true && requests.last == .screen)
            precondition(screenActions == ["prompt", "Privacy_ScreenCapture"])
            target = window.frame
            await wait(0.5)
            precondition(card.isVisible && !card.isKeyWindow)
            print("PASS: screen prompt attempt \(attempt) returned false, reopened Privacy_ScreenCapture and showed card")
        }
        Permissions.request(.screen, usePrompt: true, openSettings: { _ in
            preconditionFailure("Already granted")
        }, requestScreen: { true })
        window.close()
        print("PASS: placement, follow, hide, dismiss, reopen, bundle file URL, native prompt fallback for both permissions")
        print("PASS: idle, sequential grant, no repeated prompt, retry, completion, pre-granted, skip either step, cancellation, reopen, revocation, close while waiting, screen confirmation")
    }
}
