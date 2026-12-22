import AppKit

struct WindowInfo {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let bounds: CGRect
    let pausesWhenCovered: Bool

    var fullName: String {
        title.isEmpty || title == appName ? appName : "\(appName) — \(title)"
    }

    static func visible() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        var apps: [pid_t: (name: String, pauses: Bool)?] = [:]
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: raw), rect.width >= 200, rect.height >= 120 else { return nil }
            if apps[pid] == nil { apps[pid] = .some(describe(pid)) }
            guard let app = apps[pid] ?? nil else { return nil }
            return WindowInfo(id: id, pid: pid, appName: app.name,
                              title: info[kCGWindowName as String] as? String ?? "", bounds: rect, pausesWhenCovered: app.pauses)
        }
    }

    private static func describe(_ pid: pid_t) -> (name: String, pauses: Bool)? {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { return nil }
        return (app.localizedName ?? "App", ChromiumApp(app).map { !$0.keepsDrawing } ?? false)
    }
}
