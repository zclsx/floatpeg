import AppKit

@MainActor
enum Toast {
    private static var panel: NSPanel?

    static func show(_ text: String, in frame: CGRect) {
        panel?.orderOut(nil)
        let label = GlassWindow.text(text, weight: .medium)
        label.alignment = .center
        let stack = NSStackView(views: [label])
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 18, bottom: 12, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = Glass.wrap(stack, radius: 14)
        let size = stack.fittingSize
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            panel.orderOut(nil)
            if self.panel === panel { self.panel = nil }
        }
    }
}
