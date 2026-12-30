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

    static func request(_ step: Step, usePrompt: Bool,
                        openSettings: @MainActor (String) -> Bool = { open($0) },
                        requestScreen: () -> Bool = CGRequestScreenCaptureAccess) {
        switch step {
        case .accessibility:
            if !usePrompt && openSettings("Privacy_Accessibility") { return }
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        case .screen:
            if !usePrompt && openSettings("Privacy_ScreenCapture") { return }
            if !requestScreen() { _ = openSettings("Privacy_ScreenCapture") }
        case .confirmation:
            ScreenConfirmation.request()
        }
    }

    private static func open(_ pane: String) -> Bool {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
