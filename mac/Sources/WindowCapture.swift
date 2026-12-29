import AppKit
import ScreenCaptureKit

final class WindowCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    struct Picture: @unchecked Sendable {
        let surface: IOSurface
        fileprivate let buffer: CMSampleBuffer
        var time: TimeInterval { buffer.presentationTimeStamp.seconds }
    }

    var onFrame: ((Picture) -> Void)?
    var onStop: ((Error) -> Void)?
    private var stream: SCStream?
    private var isRunning = false
    private var isRetrying = false
    private var turn = 0
    #if TESTING
    static var failures = 0
    static var startDelay: UInt64 = 0
    #endif
    private var scale: CGFloat = 2
    private var size = CGSize.zero
    private var pace = CapturePace()
    private(set) var rate = CapturePace.full
    private let includesChildren: Bool
    private let queue = DispatchQueue(label: "floatpeg.capture", qos: .userInteractive)

    init(includesChildren: Bool = true, patience: TimeInterval = CapturePace.patience) {
        self.includesChildren = includesChildren
        pace.patience = patience
    }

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
        if size == .zero { size = window.frame.size }
        let started = (size, rate)
        let stream = SCStream(filter: filter, configuration: configuration(), delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        self.stream = stream
        isRunning = false
        try await stream.startCapture()
        #if TESTING
        try await Task.sleep(nanoseconds: Self.startDelay)
        #endif
        guard self.stream === stream else { return stream.stopCapture { _ in } }
        isRunning = true
        if started != (size, rate) { apply() }
    }

    @MainActor
    func resize(to size: CGSize) {
        self.size = size
        apply()
    }

    @MainActor
    func setHidden(_ isHidden: Bool) {
        pace.isHidden = isHidden
        wake()
    }

    @MainActor
    func wake() {
        pace.wake(at: ProcessInfo.processInfo.systemUptime)
        follow()
    }

    @MainActor
    private func follow() {
        let next = pace.rate(at: ProcessInfo.processInfo.systemUptime)
        guard next != rate else { return }
        rate = next
        apply()
    }

    @MainActor
    private func apply() {
        guard let stream, isRunning else { return }
        #if TESTING
        if Self.failures > 0 {
            Self.failures -= 1
            Log.write("vt update refused")
            return retry(stream)
        }
        #endif
        stream.updateConfiguration(configuration()) { [weak self] error in
            guard let error else { return }
            Log.write("capture update failed: \(error.localizedDescription)")
            DispatchQueue.main.async { self?.retry(stream) }
        }
    }

    @MainActor
    private func retry(_ failed: SCStream) {
        guard stream === failed, !isRetrying else { return }
        isRetrying = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.isRetrying = false
            self?.apply()
        }
    }

    @MainActor
    private func received(_ picture: Picture, _ samples: [UInt32], phase: Int, from source: SCStream) {
        guard source === stream, let onFrame else { return }
        pace.saw(samples, phase: phase, at: ProcessInfo.processInfo.systemUptime)
        follow()
        onFrame(picture)
    }

    @MainActor
    func stop() {
        onFrame = nil
        onStop = nil
        stream?.stopCapture { _ in }
        stream = nil
    }

    private func configuration() -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int(size.width * scale))
        configuration.height = max(1, Int(size.height * scale))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: rate)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.queueDepth = 6
        configuration.ignoreShadowsSingleWindow = true
        configuration.backgroundColor = .clear
        if #available(macOS 14.2, *) { configuration.includeChildWindows = includesChildren }
        return configuration
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let pixels = buffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue() else { return }
        turn = (turn + 1) % IOSurface.phases
        let picture = Picture(surface: unsafeBitCast(surface, to: IOSurface.self), buffer: buffer), phase = turn, samples = picture.surface.samples(phase: phase)
        DispatchQueue.main.async { self.received(picture, samples, phase: phase, from: stream) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            guard stream === self.stream else { return }
            self.stream = nil
            self.onStop?(error)
        }
    }

    #if TESTING
    func breakDown() {
        guard let stream else { return }
        stream.stopCapture { _ in }
        self.stream(stream, didStopWithError: NSError(domain: "FloatPeg", code: 2))
    }
    #endif
}
