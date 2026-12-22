import AppKit

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let suspendHotKeys: (Bool) -> String?
    private let pin = ShortcutButton(Settings.pinShortcut)
    private let pick = ShortcutButton(Settings.pickShortcut)
    private let login = NSSwitch()
    private let language = NSPopUpButton()
    private let onLanguageChange: () -> Void
    private let status = GlassWindow.text(" ", size: 12, color: .systemOrange)
    let window: GlassWindow

    init(suspendHotKeys: @escaping (Bool) -> String?, onLanguageChange: @escaping () -> Void) {
        self.onLanguageChange = onLanguageChange
        self.suspendHotKeys = suspendHotKeys
        let reset = NSButton(title: L("settings.reset"), target: nil, action: nil)
        reset.bezelStyle = .rounded
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let line = NSBox()
        line.boxType = .separator
        window = GlassWindow(title: L("settings.title"), width: 400, rows: [
            GlassWindow.text(L("settings.title"), size: 18, weight: .semibold),
            GlassWindow.row(GlassWindow.text(L("settings.pin")), pin),
            GlassWindow.row(GlassWindow.text(L("settings.pick")), pick),
            GlassWindow.row(status, reset),
            line,
            GlassWindow.row(GlassWindow.text(L("settings.login")), login),
            GlassWindow.row(GlassWindow.text(L("settings.language")), language),
            GlassWindow.text(L("settings.version", version), size: 11, color: .secondaryLabelColor)
        ])
        super.init()
        window.delegate = self
        reset.target = self
        reset.action = #selector(restoreDefaults)
        login.target = self
        login.action = #selector(toggleLogin)
        language.addItem(withTitle: L("settings.system"))
        for code in ["zh-Hant", "zh-Hans", "en"] {
            language.addItem(withTitle: Settings.languages[code] ?? code)
            language.lastItem?.representedObject = code
            if code == Settings.language { language.select(language.lastItem) }
        }
        language.target = self
        language.action = #selector(changeLanguage)
        login.setAccessibilityLabel(L("settings.login"))
        for button in [pin, pick] {
            button.onRecording = { [weak self] recording in self?.recordingChanged(recording) }
        }
        pin.onChange = { [weak self] in self?.apply(pin: $0, pick: Settings.pickShortcut) }
        pick.onChange = { [weak self] in self?.apply(pin: Settings.pinShortcut, pick: $0) }
    }

    func present() {
        login.state = Settings.opensAtLogin ? .on : .off
        window.present()
    }

    func windowWillClose(_ notification: Notification) { window.makeFirstResponder(nil) }

    private func recordingChanged(_ recording: Bool) {
        let error = suspendHotKeys(recording)
        if recording { show(nil) } else if let error { show(error) }
    }

    private func apply(pin newPin: Shortcut, pick newPick: Shortcut) {
        guard !newPin.matches(newPick) else { return show(L("settings.duplicate")) }
        let old = (Settings.pinShortcut, Settings.pickShortcut)
        store(newPin, newPick)
        guard let error = suspendHotKeys(false) else { return show(nil) }
        store(old.0, old.1)
        _ = suspendHotKeys(false)
        show(error)
    }

    private func store(_ newPin: Shortcut, _ newPick: Shortcut) {
        Settings.pinShortcut = newPin
        Settings.pickShortcut = newPick
        pin.shortcut = newPin
        pick.shortcut = newPick
    }

    private func show(_ text: String?) { status.stringValue = text ?? " " }

    @objc private func restoreDefaults() { apply(pin: .pin, pick: .pick) }

    @objc private func changeLanguage() {
        Settings.language = language.selectedItem?.representedObject as? String
        onLanguageChange()
    }

    @objc private func toggleLogin() {
        do { try Settings.setOpensAtLogin(login.state == .on) } catch { show(error.localizedDescription) }
        login.state = Settings.opensAtLogin ? .on : .off
    }
}
