import AppKit

@MainActor
enum HiddenWindow {
    #if TESTING
    private static let key = "hiddenWindowsInTests"
    #else
    private static let key = "hiddenWindows"
    #endif
    private static var records = HiddenRecords(UserDefaults.standard.array(forKey: key) as? [[Int]] ?? [])
    private static var retrying = false

    static func home(of id: CGWindowID) -> Home? { records.all[id]?.home }

    static func putAway(_ target: TargetWindow, home: Home) {
        records.hold(target.id, pid: target.pid, home: home)
        save()
        target.jump(to: Screens.current.corner)
    }

    static func release() {
        records.release()
        recover()
    }

    static func recover(isRetry: Bool = false) {
        for id in records.waiting {
            guard let record = records.all[id] else { continue }
            let target = TargetWindow.find(id: id, pid: record.pid, appName: "")
            guard let origin = records.rescue(id, ScreenSpace.bounds(of: id, ownedBy: record.pid), isFull: target?.isFullScreen ?? false, isRetry: isRetry, on: .current) else { continue }
            target?.move(to: origin)
            Log.write("bringing back window=\(id)")
        }
        save()
        guard !records.waiting.isEmpty, !retrying else { return }
        retrying = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            retrying = false
            recover(isRetry: true)
        }
    }

    private static func save() {
        let saved = records.saved
        if saved.isEmpty { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(saved, forKey: key) }
    }
}

extension Screens {
    static var current: Screens { Screens(frames: NSScreen.screens.map { ScreenSpace.flip($0.frame) }) }
}
