import AppKit
import ApplicationServices

@MainActor
enum Permissions {
    enum Step {
        case accessibility, screen
    }

    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screen: Bool { CGPreflightScreenCaptureAccess() }
    static var granted: Bool { accessibility && screen }

    static func request(_ step: Step, reopen: Bool) {
        switch step {
        case .accessibility:
            if reopen { return open("Privacy_Accessibility") }
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        case .screen:
            if !reopen && CGRequestScreenCaptureAccess() { return }
            open("Privacy_ScreenCapture")
        }
    }

    private static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
