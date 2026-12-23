import AppKit

final class ShortcutButton: NSButton {
    var shortcut: Shortcut { didSet { title = shortcut.label } }
    var onRecording: ((Bool) -> Void)?
    var onChange: ((Shortcut) -> Void)?
    private var recording = false

    init(_ shortcut: Shortcut) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        title = shortcut.label
        bezelStyle = .rounded
        target = self
        action = #selector(begin)
        widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    @objc private func begin() {
        guard !recording else { return finish(nil) }
        recording = true
        title = L("settings.record")
        window?.makeFirstResponder(self)
        onRecording?(true)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if recording { record(event) } else { super.keyDown(with: event) }
    }

    override func resignFirstResponder() -> Bool {
        if recording { finish(nil) }
        return super.resignFirstResponder()
    }

    private func record(_ event: NSEvent) {
        if event.keyCode == 53 { return finish(nil) }
        guard let shortcut = Shortcut(event) else { return NSSound.beep() }
        finish(shortcut)
    }

    private func finish(_ new: Shortcut?) {
        recording = false
        title = shortcut.label
        if let new { onChange?(new) }
        onRecording?(false)
    }
}
