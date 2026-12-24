import AppKit

struct ChromiumApp {
    private static let flag = "--disable-backgrounding-occluded-windows"
    private static let restoreFlag = "--restore-last-session"
    private static let featuresPrefix = "--disable-features="
    private static let pausingFeature = "NotifyCompositorOfWindowOcclusionOnMacOs"
    let app: NSRunningApplication
    let bundleURL: URL
    let arguments: [String]

    init?(_ app: NSRunningApplication) {
        guard let url = app.bundleURL, Self.isChromium(url) else { return nil }
        self.app = app
        bundleURL = url
        arguments = Self.arguments(of: app.processIdentifier)
    }

    var keepsDrawing: Bool {
        arguments.contains(Self.flag) && Self.disabledFeatures(in: arguments).contains(Self.pausingFeature)
    }

    @MainActor
    func relaunch() async throws -> pid_t {
        guard app.terminate() else { throw Failure.cannotQuit }
        for _ in 0..<150 where !app.isTerminated {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard app.isTerminated else { throw Failure.stillRunning }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = Self.keepingDrawing(arguments)
        configuration.createsNewApplicationInstance = true
        let opened = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration)
        Log.write("relaunched pid=\(opened.processIdentifier)")
        return opened.processIdentifier
    }

    enum Failure: LocalizedError {
        case cannotQuit, stillRunning

        var errorDescription: String? {
            switch self {
            case .cannotQuit: L("error.cannotQuit")
            case .stillRunning: L("error.stillRunning")
            }
        }
    }

    static func isChromium(_ bundle: URL) -> Bool {
        let files = FileManager.default
        let frameworks = bundle.appendingPathComponent("Contents/Frameworks")
        let names = (try? files.contentsOfDirectory(atPath: frameworks.path)) ?? []
        return names.contains { name in
            name.hasSuffix(".framework") && files.fileExists(
                atPath: frameworks.appendingPathComponent("\(name)/Resources/chrome_100_percent.pak").path)
        }
    }

    private static func keepingDrawing(_ arguments: [String]) -> [String] {
        let features = disabledFeatures(in: arguments).filter { $0 != pausingFeature } + [pausingFeature]
        let others = arguments.filter { $0 != flag && $0 != restoreFlag && !$0.hasPrefix(featuresPrefix) }
        return [flag, restoreFlag, featuresPrefix + features.joined(separator: ",")] + others
    }

    private static func disabledFeatures(in arguments: [String]) -> [String] {
        guard let value = arguments.last(where: { $0.hasPrefix(featuresPrefix) }) else { return [] }
        return value.dropFirst(featuresPrefix.count).split(separator: ",").map(String.init)
    }

    private static func arguments(of pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        let count = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        var index = 4
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        let values = buffer[index..<size].split(separator: 0, omittingEmptySubsequences: false).prefix(count)
        return values.dropFirst().map { String(decoding: $0, as: UTF8.self) }
    }
}
