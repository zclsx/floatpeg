import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var hotKeys: [HotKey] = []
    private(set) var picker: WindowPicker?
    private(set) var menu: StatusMenu!
    private(set) var session: (any Session)?
    private(set) lazy var settings = makeSettings()
    private(set) lazy var onboarding = OnboardingWindow()
    private var message: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let notice = OnboardingWindow.installationNotice(for: Bundle.main.bundleURL) {
            NSApp.activate(ignoringOtherApps: true)
            notice.runModal()
            NSApp.terminate(nil)
            return
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        #if PERMISSION_TEST
        statusItem.length = NSStatusItem.variableLength
        statusItem.button?.title = "Test"
        statusItem.button?.imagePosition = .imageLeft
        statusItem.button?.toolTip = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        #endif
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggleMenu)
        menu = StatusMenu(actions: .init(
            toggle: { [weak self] in self?.toggle() },
            pick: { [weak self] in self?.startPicking() },
            unpin: { [weak self] in self?.session?.end(nil) },
            conceal: { [weak self] in self?.toggleConcealed() },
            relaunch: { [weak self] in self?.confirmRelaunch() },
            openPermissions: { [weak self] in self?.onboarding.present() },
            settings: { [weak self] in self?.settings.present() },
            quit: { NSApp.terminate(nil) },
            select: { [weak self] window in self?.select(window) }
        ))
        updateIcon()
        message = suspendHotKeys(false)
        if Permissions.status.next != nil { onboarding.present() }
        Log.write("launched accessibility=\(Permissions.accessibility) screen=\(Permissions.screen) hotkeys=\(hotKeys.count)")
        HiddenWindow.recover()
        #if TESTING
        runTests()
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) { session?.end(nil) }

    @objc private func toggleMenu() {
        menu.toggle(menuState, below: menuAnchor)
    }

    var menuState: StatusMenuState {
        StatusMenuState(pinned: session?.target, pinnedPauses: session != nil && frozenWhenCovered() != nil,
                        isVideo: session is VideoSession, isConcealed: session?.isConcealed ?? false, message: message)
    }

    var menuAnchor: CGRect {
        guard let button = statusItem.button, let window = button.window else { return .zero }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    func toggle() {
        message = nil
        guard isAuthorized() else { return }
        let target = TargetWindow.focused()
        if let session, target == nil || target?.id == session.target.id { return session.end(nil) }
        guard let target else { return fail(L("error.noWindow")) }
        pin(target)
    }

    func toggleConcealed() {
        guard let session else { return NSSound.beep() }
        session.isConcealed.toggle()
        Log.write("concealed=\(session.isConcealed)")
    }

    func startPicking() {
        if let picker { return picker.cancel() }
        guard isAuthorized() else { return }
        let picker = WindowPicker(pinned: session?.target.id) { [weak self] window, video in
            self?.picker = nil
            if let window { self?.select(window, video: video) }
        }
        self.picker = picker
        picker.start()
    }

    private func makeSettings() -> SettingsWindow {
        SettingsWindow(suspendHotKeys: { [weak self] in self?.suspendHotKeys($0) }, onLanguageChange: { [weak self] in
            guard let self else { return }
            settings.window.close()
            onboarding.window.close()
            settings = makeSettings()
            onboarding = OnboardingWindow()
            settings.present()
        })
    }

    private func suspendHotKeys(_ suspended: Bool) -> String? {
        #if PERMISSION_TEST
        return nil
        #else
        hotKeys = []
        guard !suspended else { return nil }
        let bindings: [(Shortcut, @MainActor () -> Void)] = [
            (Settings.pinShortcut, { [weak self] in self?.toggle() }),
            (Settings.pickShortcut, { [weak self] in self?.startPicking() }),
            (Settings.hideShortcut, { [weak self] in self?.toggleConcealed() })
        ]
        var error: String?
        for (index, (shortcut, action)) in bindings.enumerated() {
            let hotKey = HotKey(id: UInt32(index + 1), keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) {
                MainActor.assumeIsolated { action() }
            }
            if let hotKey { hotKeys.append(hotKey) } else { error = L("error.hotkey", shortcut.label) }
        }
        return error
        #endif
    }

    func select(_ window: WindowInfo, video: WebVideo? = nil) {
        message = nil
        if video == nil, let pinned = session as? PinSession, pinned.target.id == window.id { return pinned.end(nil) }
        guard isAuthorized() else { return }
        guard let target = TargetWindow.find(window) else { return fail(L("error.cannotPin")) }
        pin(target, video: video)
    }

    private func isAuthorized() -> Bool {
        if !Permissions.granted { onboarding.present() }
        return Permissions.granted
    }

    func pin(_ target: TargetWindow, video: WebVideo? = nil) {
        session?.end(nil)
        Log.write("pin window=\(target.id) video=\(video != nil)")
        let onEnd: (String?) -> Void = { [weak self] message in
            self?.session = nil
            self?.message = message
            self?.updateIcon()
        }
        let session: (any Session)? = if let video {
            VideoSession(target: target, video: video, onEnd: onEnd)
        } else {
            PinSession(target: target, onEnd: onEnd)
        }
        guard let session else {
            updateIcon()
            return fail(L("error.cannotPin"))
        }
        self.session = session
        session.start()
        updateIcon()
    }

    private func frozenWhenCovered() -> ChromiumApp? {
        let app = session.flatMap { NSRunningApplication(processIdentifier: $0.target.pid) }
            ?? NSWorkspace.shared.frontmostApplication
        guard let app, let chromium = ChromiumApp(app), !chromium.keepsDrawing else { return nil }
        return chromium
    }

    func confirmRelaunch() {
        guard let chromium = frozenWhenCovered() else { return }
        let name = chromium.app.localizedName ?? "App"
        let previous = NSWorkspace.shared.frontmostApplication
        let titles = WindowInfo.visible().filter { $0.pid == chromium.app.processIdentifier }.map { "・\($0.fullName)" }
        let alert = NSAlert()
        alert.icon = chromium.app.icon
        alert.messageText = L("relaunch.title", name)
        alert.informativeText = L("relaunch.body", name, titles.prefix(5).joined(separator: "\n"))
        alert.addButton(withTitle: L("common.cancel"))
        alert.addButton(withTitle: L("relaunch.confirm"))
        NSApp.activate(ignoringOtherApps: true)
        let confirmed = alert.runModal() == .alertSecondButtonReturn
        Log.write("relaunch confirmed=\(confirmed)")
        if let previous, previous.processIdentifier != getpid() {
            NSApp.yieldActivation(to: previous)
            previous.activate()
        }
        if confirmed { relaunch(chromium) }
    }

    func relaunch(_ chromium: ChromiumApp) {
        let isVideo = session is VideoSession
        session?.end(nil)
        Task {
            do {
                let pid = try await chromium.relaunch()
                await pinFirstWindow(of: pid, isVideo: isVideo)
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private func pinFirstWindow(of pid: pid_t, isVideo: Bool) async {
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard session == nil else { return }
            if let window = WindowInfo.visible().first(where: { $0.pid == pid }), let target = TargetWindow.find(window) {
                if isVideo { return startPicking() }
                return pin(target)
            }
        }
        fail(L("error.pickManually"))
    }

    private func fail(_ text: String) {
        message = text
        Log.write(text)
        NSSound.beep()
    }

    private func updateIcon() {
        let image = NSImage(named: session == nil ? "MenuBarIdle" : "MenuBarActive")
        image?.isTemplate = true
        image?.accessibilityDescription = "FloatPeg"
        statusItem.button?.image = image
    }
}
