import AppKit
import ScreenCaptureKit

final class WindowCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    var onFrame: ((IOSurface) -> Void)?
    var onStop: ((Error) -> Void)?
    private var stream: SCStream?
    private var scale: CGFloat = 2
    private let includesChildren: Bool
    private let queue = DispatchQueue(label: "floatpeg.capture", qos: .userInteractive)

    init(includesChildren: Bool = true) { self.includesChildren = includesChildren }

    private static func find(_ windowID: CGWindowID) async throws -> SCWindow? {
        for onScreenOnly in [true, false] {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: onScreenOnly)
            if let window = content.windows.first(where: { $0.windowID == windowID }) { return window }
        }
        return nil
    }

    @MainActor
    func start(windowID: CGWindowID) async throws {
        guard let window = try await Self.find(windowID) else {
            throw NSError(domain: "FloatPeg", code: 1, userInfo: [NSLocalizedDescriptionKey: L("error.captureMissing")])
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        scale = CGFloat(filter.pointPixelScale)
        let stream = SCStream(filter: filter, configuration: configuration(for: window.frame.size), delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    @MainActor
    func resize(to size: CGSize) {
        let configuration = configuration(for: size)
        stream?.updateConfiguration(configuration) { error in
            if let error { Log.write("resize failed: \(error.localizedDescription)") }
        }
    }

    @MainActor
    func stop() {
        onFrame = nil
        onStop = nil
        stream?.stopCapture { _ in }
        stream = nil
    }

    private func configuration(for size: CGSize) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int(size.width * scale))
        configuration.height = max(1, Int(size.height * scale))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.backgroundColor = .clear
        if #available(macOS 14.2, *) { configuration.includeChildWindows = includesChildren }
        return configuration
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let pixels = buffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { self.onFrame?(unsafeBitCast(surface, to: IOSurface.self)) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onStop?(error) }
    }
}
