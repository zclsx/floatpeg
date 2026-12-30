import AppKit
import ApplicationServices

struct WebVideo {
    enum Presence { case shown, elsewhere, lost, unsure }

    private static let names = ["video", "player"]
    private static let smallest = CGSize(width: 240, height: 135)
    private static let deepest = 40
    private static let mostVisits = 400
    private static let levels = 5
    private let app: AXUIElement
    private let element: AXUIElement
    private let container: AXUIElement
    private let page: AXUIElement
    let frame: CGRect
    private let memory = Memory()

    private final class Memory: @unchecked Sendable {
        var seen: (video: CGRect, page: CGRect, player: CGRect)?
        private let lock = NSLock()
        private var answers: [AXError] = []

        func isNew(_ latest: AXError...) -> Bool {
            lock.withLock {
                defer { answers = latest }
                return answers != latest
            }
        }
    }

    static func at(_ point: CGPoint, pid: pid_t) -> WebVideo? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let hit = hit(app, point) else { return nil }
        return on(ancestors(of: hit), at: point, app: app)
    }

    static func find(_ last: CGRect, in window: AXUIElement, pid: pid_t) -> WebVideo? {
        let app = AXUIElementCreateApplication(pid), point = CGPoint(x: last.midX, y: last.midY)
        var visits = 0
        func search(_ path: [AXUIElement], inPage: Bool) -> WebVideo? {
            visits += 1
            guard visits < mostVisits, path.count < deepest * 2, let element = path.first else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.2)
            let inPage = inPage || role(of: element) == "AXWebArea"
            let path = role(of: element) == "AXWebArea" ? [element] : path
            for child in (value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed() {
                guard let frame = frame(of: child), frame.contains(point) else { continue }
                if let found = search([child] + path, inPage: inPage) { return found }
            }
            guard inPage, let found = on(path, at: point, app: app),
                  abs(found.frame.width - last.width) < 2, abs(found.frame.height - last.height) < 2 else { return nil }
            return found
        }
        return search([window], inPage: false)
    }

    private static func on(_ path: [AXUIElement], at point: CGPoint, app: AXUIElement) -> WebVideo? {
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

    var isLost: Bool { isLost(roleAnswer) }

    private func isLost(_ answer: AXError) -> Bool { answer != .success && answer != .cannotComplete }

    private var roleAnswer: AXError {
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(page, kAXRoleAttribute as CFString, &role)
    }

    func sharesPage(with other: WebVideo) -> Bool { CFEqual(page, other.page) }

    func presence(in target: TargetWindow) -> Presence {
        #if TESTING
        if Self.isStalled { return .unsure }
        #endif
        var window: CFTypeRef?
        let answer = AXUIElementCopyAttributeValue(page, kAXWindowAttribute as CFString, &window)
        if answer == .success, let window { return target.isSame(window as! AXUIElement) ? .shown : .elsewhere }
        let role = answer == .cannotComplete ? answer : roleAnswer
        if memory.isNew(answer, role) { Log.write("video page window=\(answer.rawValue) role=\(role.rawValue)") }
        return role == .cannotComplete ? .unsure : isLost(role) ? .lost : .elsewhere
    }

    func frameInsidePage() -> CGRect? {
        guard Self.value(page, kAXWindowAttribute) != nil, let frame = Self.frame(of: element), let area = Self.frame(of: page),
              frame.width >= 40, frame.height >= 40, area.insetBy(dx: -2, dy: -2).contains(frame) else { return nil }
        if let seen = memory.seen, seen.video == frame, seen.page == area { return seen.player }
        let outer = Self.player(around: element, frame)
        let player = area.insetBy(dx: -2, dy: -2).contains(outer) ? outer : frame
        memory.seen = (frame, area, player)
        return player
    }

    #if TESTING
    nonisolated(unsafe) static var isStalled = false
    var probe: String {
        var path = [page], broken: [String] = []
        while path.count < 80, let next = Self.value(path.last!, kAXParentAttribute) { path.append(next as! AXUIElement) }
        for (child, parent) in zip(path, path.dropFirst()) {
            let children = Self.value(parent, kAXChildrenAttribute) as? [AXUIElement] ?? []
            if !children.contains(where: { CFEqual($0, child) }) { broken.append(Self.role(of: parent) ?? "nil") }
        }
        let window = Self.value(page, kAXWindowAttribute).map { $0 as! AXUIElement }
        return "role=\(Self.role(of: page) ?? "nil") frame=\(Self.frame(of: page) ?? .zero) chain=\(path.count) top=\(Self.role(of: path.last!) ?? "nil") broken=\(broken) window=\(window != nil) title=\(window.flatMap { Self.value($0, kAXTitleAttribute) as? String } ?? "nil") page=\(Self.value(page, kAXTitleAttribute) as? String ?? "nil") doc=\(window.flatMap { Self.value($0, "AXDocument") as? String } ?? "nil") url=\(Self.value(page, "AXURL") as? URL as Any)"
    }
    #endif

    private static func player(around element: AXUIElement, _ video: CGRect) -> CGRect {
        var player = video, current = element
        for _ in 0..<levels {
            guard let parent = value(current, kAXParentAttribute) else { break }
            current = parent as! AXUIElement
            guard role(of: current) != "AXWebArea" else { break }
            guard isVideo(current), let frame = frame(of: current), FloatShape.isPlayer(frame, around: video) else { continue }
            player = player.union(frame)
        }
        return player
    }

    func look(in window: CGWindowID, of pid: pid_t) -> Tracking.Sight {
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
