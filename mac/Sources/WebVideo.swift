import AppKit
import ApplicationServices

struct WebVideo {
    enum Sight: Equatable {
        case clear(CGRect), away, unknown(CGRect)

        var frame: CGRect? {
            switch self {
            case .clear(let frame), .unknown(let frame): frame
            case .away: nil
            }
        }
    }

    private static let names = ["video", "player"]
    private static let smallest = CGSize(width: 240, height: 135)
    private static let deepest = 40
    private static let levels = 5
    private let app: AXUIElement
    private let element: AXUIElement
    private let container: AXUIElement
    private let page: AXUIElement
    let frame: CGRect

    static func at(_ point: CGPoint, pid: pid_t) -> WebVideo? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let hit = hit(app, point) else { return nil }
        let path = ancestors(of: hit)
        guard let page = path.last, role(of: page) == "AXWebArea" else { return nil }
        let videos = path.dropLast().compactMap { element -> (element: AXUIElement, frame: CGRect)? in
            guard isVideo(element), let frame = frame(of: element), frame.contains(point),
                  frame.width >= smallest.width, frame.height >= smallest.height else { return nil }
            return (element, frame)
        }
        guard let video = videos.first else { return nil }
        let container = videos.last { $0.frame.width * $0.frame.height <= video.frame.width * video.frame.height * 2 } ?? video
        return WebVideo(app: app, element: video.element, container: container.element, page: page, frame: player(around: video.element, video.frame))
    }

    func frameInsidePage() -> CGRect? {
        guard let frame = Self.frame(of: element), let area = Self.frame(of: page),
              frame.width >= 40, frame.height >= 40, area.insetBy(dx: -2, dy: -2).contains(frame) else { return nil }
        let player = Self.player(around: element, frame)
        return area.insetBy(dx: -2, dy: -2).contains(player) ? player : frame
    }

    private static func player(around element: AXUIElement, _ video: CGRect) -> CGRect {
        var player = video, current = element
        for _ in 0..<levels {
            guard let parent = value(current, kAXParentAttribute) else { break }
            current = parent as! AXUIElement
            guard role(of: current) != "AXWebArea" else { break }
            guard isVideo(current), let frame = frame(of: current), hasBars(frame, beside: video) else { continue }
            player = player.union(frame)
        }
        return player
    }

    private static func hasBars(_ player: CGRect, beside video: CGRect) -> Bool {
        abs(player.midX - video.midX) < 2 && abs(player.midY - video.midY) < 2
            && (abs(player.height - video.height) < 2 || abs(player.width - video.width) < 2)
            && player.width * player.height <= video.width * video.height * 2
    }

    func look(in window: CGWindowID, of pid: pid_t) -> Sight {
        guard let frame = frameInsidePage() else { return .away }
        for y in [0.05, 0.95] {
            let points = [0.25, 0.75].map { CGPoint(x: frame.minX + frame.width * $0, y: frame.minY + frame.height * y) }
            guard points.allSatisfy({ ScreenSpace.topWindow(of: pid, at: $0) == window }) else { return .unknown(frame) }
            guard points.contains(where: covers) else { return .away }
        }
        return .clear(frame)
    }

    private func covers(_ point: CGPoint) -> Bool {
        _ = Self.hit(app, point)
        usleep(15_000)
        guard let hit = Self.hit(app, point) else { return false }
        return Self.ancestors(of: hit).contains { CFEqual($0, container) }
    }

    private static func hit(_ app: AXUIElement, _ point: CGPoint) -> AXUIElement? {
        var element: AXUIElement?
        return AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &element) == .success ? element : nil
    }

    private static func ancestors(of element: AXUIElement) -> [AXUIElement] {
        var path = [element]
        while path.count < deepest, let last = path.last {
            AXUIElementSetMessagingTimeout(last, 0.2)
            guard role(of: last) != "AXWebArea", let parent = value(last, kAXParentAttribute) else { break }
            path.append(parent as! AXUIElement)
        }
        return path
    }

    private static func role(of element: AXUIElement) -> String? { value(element, kAXRoleAttribute) as? String }

    private static func isVideo(_ element: AXUIElement) -> Bool {
        if value(element, kAXSubroleAttribute) as? String == "AXVideo" { return true }
        let id = value(element, "AXDOMIdentifier") as? String ?? ""
        let classes = value(element, "AXDOMClassList") as? [String] ?? []
        return ([id] + classes).contains { name in names.contains { name.lowercased().contains($0) } }
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let value = value(element, "AXFrame"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        return AXValueGetValue(value as! AXValue, .cgRect, &frame) ? frame : nil
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
