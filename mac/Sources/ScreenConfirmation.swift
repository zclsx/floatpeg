import AppKit
import ScreenCaptureKit

@MainActor
enum ScreenConfirmation {
    private static var running = false

    static var isPrompting: Bool {
        guard let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains {
            $0[kCGWindowOwnerName as String] as? String == "UserNotificationCenter" && $0[kCGWindowLayer as String] as? Int ?? 0 > 0
        }
    }

    static func request() {
        guard !running else { return }
        running = true
        Task {
            defer { running = false }
            do {
                try await captureOnce()
                try await Task.sleep(nanoseconds: 1_500_000_000)
                while isPrompting { try await Task.sleep(nanoseconds: 300_000_000) }
                Settings.screenConfirmed = true
            } catch {
                NSLog("FloatPeg screen confirmation failed: %@", error.localizedDescription)
            }
        }
    }

    private static func captureOnce() async throws {
        guard let display = try await SCShareableContent.current.displays.first else { throw CocoaError(.featureUnsupported) }
        let configuration = SCStreamConfiguration()
        configuration.width = 2
        configuration.height = 2
        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: nil)
        try await stream.startCapture()
        try? await stream.stopCapture()
    }
}
