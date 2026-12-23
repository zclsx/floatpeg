import AppKit

final class GlassDropdown: NSButton {
    struct Item {
        let title: String
        let value: String?
    }

    let panel = GlassPanel()
    var onSelect: ((String?) -> Void)?
    private let items: [Item]
    private let selected: Int
    private var closedAt = Date.distantPast

    init(_ items: [Item], selected value: String?) {
        self.items = items
        selected = items.firstIndex { $0.value == value } ?? 0
        super.init(frame: .zero)
        title = items[selected].title
        let symbol = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        let chevron = NSImageView(image: symbol ?? NSImage())
        chevron.translatesAutoresizingMaskIntoConstraints = false
        addSubview(chevron)
        NSLayoutConstraint.activate([
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        ])
        bezelStyle = .rounded
        target = self
        action = #selector(toggle)
        setAccessibilityRole(.popUpButton)
        setAccessibilityValue(title)
        widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        panel.onClose = { [weak self] in
            self?.closedAt = Date()
            if NSApp.isActive { self?.window?.makeKey() }
        }
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    @objc private func toggle() {
        guard let window, Date().timeIntervalSince(closedAt) > 0.25 else { return }
        let rows = items.enumerated().map { index, item in
            MenuRow(icon: index == selected ? NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil) : nil,
                    title: item.title, radius: 9) { [weak self] in
                guard let self else { return }
                panel.dismiss()
                if index != selected { onSelect?(item.value) }
            }
        }
        let visible = convert(alignmentRect(forFrame: frame), from: superview)
        panel.present(rows, below: window.convertToScreen(convert(visible, to: nil)), width: visible.width, padding: 5, radius: 14)
    }
}
