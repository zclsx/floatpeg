import AppKit

@main @MainActor
struct OnboardingTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await exerciseGuide()
            app.terminate(nil)
        }
        app.run()
    }

    static func exerciseGuide() async {
        var status = Permissions.Status(confirmed: true)
        var requests: [Permissions.Step] = []
        var retries: [Bool] = []
        let guide = OnboardingWindow(read: { status }, request: { step, reopen in
            requests.append(step)
            retries.append(reopen)
        })
        let window = guide.window
        func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
        let controls = views(window.contentView!)
        let buttons = controls.compactMap { $0 as? NSButton }
        let start = buttons.first { $0.keyEquivalent == "\r" }!
        func wait(_ seconds: Double = 1.2) async { try? await Task.sleep(for: .seconds(seconds)) }
        func hasStatus(_ key: String, _ arguments: CVarArg...) -> Bool {
            controls.compactMap { $0 as? NSTextField }.contains { $0.stringValue == String(format: L(key), arguments: arguments) }
        }
        func snapshot(_ name: String) async {
            guard let folder = ProcessInfo.processInfo.environment["PREVIEWS"] else { return }
            await wait(0.3)
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), "\(folder)/\(name).png"]
            try! capture.run()
            capture.waitUntilExit()
            precondition(capture.terminationStatus == 0)
        }

        guide.present()
        await wait()
        precondition(requests.isEmpty && window.isVisible && start.title == L("onboarding.start"))
        await snapshot("start")
        start.performClick(nil)
        await wait()
        precondition(requests == [.accessibility] && hasStatus("onboarding.enable"))
        await snapshot("accessibility")
        status.accessibility = true
        await wait()
        precondition(requests == [.accessibility, .screen] && hasStatus("onboarding.granted"))
        await snapshot("screen")
        await wait()
        precondition(requests.count == 2 && retries == [false, false])
        status.screen = true
        await wait()
        precondition(window.isVisible && requests.count == 2 && start.title == L("onboarding.finish"))
        precondition(hasStatus("onboarding.ready", Settings.pinShortcut.label))
        await snapshot("done")
        start.performClick(nil)
        precondition(!window.isVisible && requests.count == 2)
        guide.present()
        precondition(!window.isVisible && requests.count == 2)

        status = .init(accessibility: true, screen: false, confirmed: true)
        guide.present()
        precondition(start.title == L("onboarding.start"))
        start.performClick(nil)
        precondition(requests.count == 3 && requests.last == .screen && retries.last == false)
        start.performClick(nil)
        precondition(requests.last == .screen && retries == [false, false, false, true])
        window.close()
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
        print("PASS: idle, sequential grant, no repeated prompt, retry, completion, pre-granted, skip either step, cancellation, reopen, revocation, close while waiting, screen confirmation")
    }
}
