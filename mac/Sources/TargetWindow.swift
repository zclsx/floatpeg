import AppKit
import ApplicationServices

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

private typealias SetWindowLocation = @convention(c) (CGEvent, CGPoint) -> Void
private let setWindowLocation = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation")
    .map { unsafeBitCast($0, to: SetWindowLocation.self) }
private let windowNumberField = CGEventField(rawValue: 51)!

struct TargetWindow {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    private let appElement: AXUIElement
    private let element: AXUIElement

    static func focused() -> TargetWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid() else { return nil }
        let appElement = makeAppElement(app.processIdentifier)
        guard let window = focusedWindow(of: appElement), let id = windowID(of: window) else { return nil }
        return TargetWindow(id: id, pid: app.processIdentifier, appName: app.localizedName ?? "App",
                            appElement: appElement, element: window)
    }

    static func find(_ info: WindowInfo) -> TargetWindow? { find(id: info.id, pid: info.pid, appName: info.appName) }

    static func find(id: CGWindowID, pid: pid_t, appName: String) -> TargetWindow? {
        let appElement = makeAppElement(pid)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        guard let windows = value as? [AXUIElement],
              let window = windows.first(where: { windowID(of: $0) == id }) else { return nil }
        return TargetWindow(id: id, pid: pid, appName: appName, appElement: appElement, element: window)
    }

    var bounds: CGRect? { ScreenSpace.bounds(of: id) }

    var isInUse: Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        guard let window = Self.focusedWindow(of: appElement),
              let focusedID = Self.windowID(of: window), focusedID != id else { return true }
        return Self.string(window, kAXSubroleAttribute) != kAXStandardWindowSubrole
    }

    var focusedSibling: TargetWindow? {
        guard let window = Self.focusedWindow(of: appElement), let focused = Self.windowID(of: window), focused != id,
              Self.string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole else { return nil }
        return TargetWindow(id: focused, pid: pid, appName: appName, appElement: appElement, element: window)
    }

    func focus() { AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue) }

    var isFullScreen: Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &value) == .success && value as? Bool == true
    }

    #if TESTING
    func setFullScreen(_ on: Bool) { AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, on as CFBoolean) }

    func resize(to size: CGSize) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
    }
    #endif

    func move(to origin: CGPoint) {
        var origin = origin
        guard let value = AXValueCreate(.cgPoint, &origin) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
    }

    struct Page: Equatable {
        let title: String?
        let address: String?

        func isSame(as other: Page) -> Bool { address != nil && address == other.address }

        func isOther(than page: Page) -> Bool { address != nil && address != page.address }
    }

    var page: Page { Page(title: Self.string(element, kAXTitleAttribute), address: Self.string(element, kAXDocumentAttribute)) }

    func isSame(_ window: AXUIElement) -> Bool { CFEqual(window, element) }

    func webVideo(near frame: CGRect) -> WebVideo? { WebVideo.find(frame, in: element, pid: pid) }

    func jump(to origin: CGPoint) {
        if !NSWorkspace.shared.isVoiceOverEnabled, Self.isOn(appElement, Self.enhanced) { describePages(false) }
        move(to: origin)
    }

    func describePages(_ on: Bool) { AXUIElementSetAttributeValue(appElement, Self.enhanced, on as CFBoolean) }

    private static let enhanced = "AXEnhancedUserInterface" as CFString

    private static func isOn(_ element: AXUIElement, _ attribute: CFString) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute, &value) == .success && value as? Bool == true
    }

    func scroll(_ event: CGEvent) {
        guard let copy = event.copy(), let bounds else { return }
        if copy.getIntegerValueField(.scrollWheelEventScrollCount) == 0 {
            copy.setIntegerValueField(.scrollWheelEventScrollCount, value: 1)
        }
        send(copy, at: CGPoint(x: event.location.x - bounds.minX, y: event.location.y - bounds.minY))
    }

    func send(_ event: CGEvent, at point: CGPoint = .zero) {
        guard let bounds, let setWindowLocation else { return }
        event.location = CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y)
        for field in [windowNumberField, .mouseEventWindowUnderMousePointer, .mouseEventWindowUnderMousePointerThatCanHandleThisEvent] {
            event.setIntegerValueField(field, value: Int64(id))
        }
        setWindowLocation(event, point)
        event.postToPid(pid)
    }

    func sendMouse(_ type: CGEventType, at point: CGPoint) {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .left) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        send(event, at: point)
    }

    func bringToFront() {
        focus()
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    func isTopmost(at point: CGPoint) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return false }
        for info in list {
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: raw), rect.contains(point) else { continue }
            return info[kCGWindowNumber as String] as? CGWindowID == id
        }
        return false
    }

    private static func makeAppElement(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)
        return element
    }

    private static func focusedWindow(of app: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func windowID(of element: AXUIElement) -> CGWindowID? {
        var id = CGWindowID(0)
        return _AXUIElementGetWindow(element, &id) == .success && id != 0 ? id : nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? String
    }
}
