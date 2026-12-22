import Foundation

enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/FloatPeg.log")
    private static let limit = 512 * 1024
    private static let formatter = ISO8601DateFormatter()

    static func write(_ message: String) {
        let data = Data("\(formatter.string(from: Date())) \(message)\n".utf8)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size < limit, let handle = try? FileHandle(forWritingTo: url) else {
            try? data.write(to: url)
            return
        }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
        try? handle.close()
    }
}
