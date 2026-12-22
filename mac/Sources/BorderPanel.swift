import AppKit

final class BorderPanel: NSPanel {
    init(cornerRadius: CGFloat = 16) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        let view = NSView()
        view.wantsLayer = true
        view.layer?.borderWidth = 4
        view.layer?.cornerRadius = cornerRadius + 3
        view.layer?.cornerCurve = .continuous
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        contentView = view
    }

    func surround(_ frame: CGRect) {
        let outer = frame.insetBy(dx: -3, dy: -3)
        let screen = NSScreen.screens.max { area($0.frame, outer) < area($1.frame, outer) }
        setFrame(screen.map { outer.intersection($0.visibleFrame) } ?? outer, display: true)
        orderFrontRegardless()
    }

    private func area(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let overlap = a.intersection(b)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }

    static func flash(around frame: CGRect, cornerRadius: CGFloat) {
        let panel = BorderPanel(cornerRadius: cornerRadius)
        panel.surround(frame)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.4
                panel.animator().alphaValue = 0
            }, completionHandler: { panel.orderOut(nil) })
        }
    }
}
