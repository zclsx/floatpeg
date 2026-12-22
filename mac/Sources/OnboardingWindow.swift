import AppKit

@MainActor
final class OnboardingWindow: NSObject, NSWindowDelegate {
    private let accessibility = Status()
    private let screen = Status()
    private let confirmation = Status()
    private let setup = NSButton(title: L("onboarding.start"), target: nil, action: nil)
    private let restart = NSButton(title: L("onboarding.restart"), target: nil, action: nil)
    private let hint = GlassWindow.text(L("onboarding.hint"), size: 12, color: .secondaryLabelColor)
    private let read: @MainActor () -> Permissions.Status
    private let request: @MainActor (Permissions.Step, Bool) -> Void
    private var waitingFor: Permissions.Step?
    private var timer: Timer?
    private var finished = false
    private var restartFailed = false
    let window: GlassWindow

    init(read: @escaping @MainActor () -> Permissions.Status = { Permissions.status },
         request: @escaping @MainActor (Permissions.Step, Bool) -> Void = { Permissions.request($0, reopen: $1) }) {
        self.read = read
        self.request = request
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 54).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 54).isActive = true
        let header = NSStackView(views: [icon, GlassWindow.text(L("onboarding.title"), size: 21, weight: .semibold)])
        header.spacing = 10
        let divider = NSBox()
        divider.boxType = .separator
        setup.bezelStyle = .rounded
        setup.keyEquivalent = "\r"
        restart.bezelStyle = .inline
        restart.isHidden = true
        let help = NSStackView(views: [hint, restart])
        help.alignment = .leading
        help.orientation = .vertical
        help.spacing = 3
        window = GlassWindow(title: L("onboarding.title"), width: 490, rows: [
            header,
            GlassWindow.text(L("onboarding.body")),
            Self.item("onboarding.accessibility", accessibility),
            Self.item("onboarding.screen", screen),
            Self.item("onboarding.confirmation", confirmation),
            divider,
            GlassWindow.row(help, setup)
        ])
        super.init()
        window.delegate = self
        setup.target = self
        setup.action = #selector(start)
        restart.target = self
        restart.action = #selector(relaunch)
    }

    func present() {
        let status = read()
        guard status.next != nil else { return window.close() }
        finished = false
        restartFailed = false
        update(status)
        window.present()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        waitingFor = nil
    }

    @objc private func start() {
        if finished { window.close() } else { refresh(userInitiated: true) }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        waitingFor = nil
        finished = true
        update(read())
    }

    private func refresh(userInitiated: Bool = false) {
        let status = read()
        guard let next = status.next else { return finish() }
        let previous = waitingFor
        let advance = previous == .accessibility && next == .screen
        if userInitiated || advance {
            waitingFor = next
        } else if previous != next {
            waitingFor = nil
        }
        update(status)
        if userInitiated || advance { request(next, previous == next) }
    }

    func update(_ status: Permissions.Status) {
        accessibility.show(granted: status.accessibility, current: waitingFor == .accessibility)
        screen.show(granted: status.screen, current: waitingFor == .screen)
        confirmation.show(granted: status.screen && status.confirmed, current: waitingFor == .confirmation, prompt: "onboarding.confirm")
        restart.isHidden = waitingFor != .screen
        if finished {
            setup.title = L("onboarding.finish")
            hint.stringValue = L("onboarding.ready", Settings.pinShortcut.label)
        } else {
            setup.title = L(status.next == .confirmation ? "onboarding.continue" : waitingFor == nil ? "onboarding.start" : "onboarding.reopen")
            hint.stringValue = L(waitingFor != .screen ? "onboarding.hint" : restartFailed ? "onboarding.restartFailed" : "onboarding.restartHint")
        }
    }

    @objc private func relaunch() {
        restart.isEnabled = false
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let error else { return NSApp.terminate(nil) }
                NSLog("FloatPeg restart failed: %@", error.localizedDescription)
                self?.restartFailed = true
                self?.restart.isEnabled = true
                self?.refresh()
            }
        }
    }

    @MainActor private struct Status {
        let icon = NSImageView()
        let label = NSTextField(labelWithString: L("onboarding.pending"))

        func show(granted: Bool, current: Bool, prompt: String = "onboarding.enable") {
            let symbol = granted ? "checkmark.circle.fill" : current ? "arrow.right.circle.fill" : "circle"
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            icon.contentTintColor = granted ? .systemGreen : current ? .controlAccentColor : .tertiaryLabelColor
            label.stringValue = L(granted ? "onboarding.granted" : current ? prompt : "onboarding.pending")
            label.textColor = granted || current ? .labelColor : .secondaryLabelColor
        }
    }

    private static func item(_ key: String, _ status: Status) -> NSView {
        status.label.font = .systemFont(ofSize: 12, weight: .medium)
        status.icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        status.label.setContentHuggingPriority(.required, for: .horizontal)
        let badge = NSStackView(views: [status.icon, status.label])
        badge.setHuggingPriority(.required, for: .horizontal)
        badge.spacing = 5
        let stack = NSStackView(views: [
            GlassWindow.text(L(key), weight: .medium),
            GlassWindow.text(L("\(key)Why"), size: 12, color: .secondaryLabelColor)
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        return GlassWindow.row(stack, badge)
    }
}
