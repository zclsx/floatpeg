import AppKit

@MainActor
struct HiddenWindow {
    #if TESTING
    private static let key = "hiddenWindowInTests"
    #else
    private static let key = "hiddenWindow"
    #endif
    let target: TargetWindow
    let home: CGPoint
    private let size: CGSize

    init?(_ target: TargetWindow, bounds: CGRect) {
        guard Self.isReachable(bounds) else { return nil }
        self.target = target
        home = bounds.origin
        size = bounds.size
        putAway()
    }

    func putAway() {
        UserDefaults.standard.set([Int(target.id), Int(target.pid), Int(home.x), Int(home.y)], forKey: Self.key)
        let edge = NSScreen.screens.map { ScreenSpace.flip($0.frame) }.max { $0.maxX < $1.maxX } ?? .zero
        target.move(to: CGPoint(x: edge.maxX - 1, y: edge.maxY - 1))
    }

    func isFullScreen(_ bounds: CGRect) -> Bool { bounds.size != size && Self.fillsScreen(bounds) }

    static func fillsScreen(_ bounds: CGRect) -> Bool { NSScreen.screens.contains { $0.frame.size == bounds.size } }

    static func isReachable(_ bounds: CGRect) -> Bool {
        NSScreen.screens.contains { screen in
            let seen = ScreenSpace.flip(screen.frame).intersection(bounds)
            return seen.width >= 60 && seen.height >= 60
        }
    }

    static func recover() {
        guard let saved = UserDefaults.standard.array(forKey: key) as? [Int], saved.count == 4 else { return }
        let id = CGWindowID(saved[0])
        let bounds = ScreenSpace.bounds(of: id)
        if let bounds, fillsScreen(bounds) { return }
        guard let bounds, !isReachable(bounds) else {
            return UserDefaults.standard.removeObject(forKey: key)
        }
        TargetWindow.find(id: id, pid: pid_t(saved[1]), appName: "")?.move(to: CGPoint(x: saved[2], y: saved[3]))
        Log.write("bringing back window=\(id)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { recover() }
    }
}
