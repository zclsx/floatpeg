import AppKit
import ApplicationServices

@MainActor
enum Permissions {
    enum Step {
        case accessibility, screen, confirmation
    }

    struct Status {
        var accessibility = false
        var screen = false
        var confirmed = false

        var next: Step? {
            !accessibility ? .accessibility : !screen ? .screen : !confirmed ? .confirmation : nil
        }
    }

    static var status: Status {
        Status(accessibility: accessibility, screen: screen, confirmed: Settings.screenConfirmed)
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
        case .confirmation:
            ScreenConfirmation.request()
        }
    }

    private static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
