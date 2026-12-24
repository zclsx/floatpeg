import AppKit

@MainActor
final class WindowDrag {
    private var timer: Timer?
    private var restingOrigin: CGPoint?
    private var restingTicks = 0
    private var onEnd: ((CGPoint) -> Void)?
    var isActive: Bool { timer != nil }

    func begin(_ window: NSWindow, with press: NSEvent, onEnd: @escaping (CGPoint) -> Void) {
        guard !isActive else { return }
        self.onEnd = onEnd
        restingOrigin = nil
        restingTicks = 0
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self, weak window] _ in
            MainActor.assumeIsolated { self?.track(window) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        window.performDrag(with: press)
    }

    private func track(_ window: NSWindow?) {
        guard let window else { return stop() }
        guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
        let origin = ScreenSpace.bounds(of: CGWindowID(window.windowNumber))?.origin ?? ScreenSpace.flip(window.frame).origin
        restingTicks = origin == restingOrigin ? restingTicks + 1 : 0
        restingOrigin = origin
        guard restingTicks >= 3 else { return }
        let done = onEnd
        stop()
        done?(origin)
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        onEnd = nil
    }
}
