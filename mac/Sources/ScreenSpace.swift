import AppKit

enum ScreenSpace {
    static func flip(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    static func bounds(of window: CGWindowID, ownedBy pid: pid_t? = nil) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]],
              pid == nil || list.first?[kCGWindowOwnerPID as String] as? pid_t == pid,
              let raw = list.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: raw)
    }

    static func topWindow(of pid: pid_t, at point: CGPoint) -> CGWindowID? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let top = list.first { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary else { return false }
            return CGRect(dictionaryRepresentation: raw)?.contains(point) ?? false
        }
        return top?[kCGWindowNumber as String] as? CGWindowID
    }

    static func isCovered(_ window: CGWindowID) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        var above: [CGRect] = []
        for info in list {
            guard let raw = info[kCGWindowBounds as String] as? NSDictionary, let bounds = CGRect(dictionaryRepresentation: raw) else { continue }
            guard info[kCGWindowNumber as String] as? CGWindowID == window else {
                if info[kCGWindowLayer as String] as? Int == 0, info[kCGWindowAlpha as String] as? Double == 1 { above.append(bounds) }
                continue
            }
            let seen = NSScreen.screens.map { flip($0.frame).intersection(bounds) }.filter { !$0.isEmpty }
            return seen.allSatisfy { part in above.contains { $0.contains(part) } }
        }
        return true
    }

    static var mouse: CGPoint {
        flip(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
    }
}
