import AppKit

@MainActor
final class PageReader {
    struct Query {
        let window: CGRect
        let last: CGRect
        let expected: CGRect
        let address: String?
        let isAway: Bool
    }

    struct Reading {
        let answer: Tracking.Answer
        let video: WebVideo
    }

    private(set) var video: WebVideo
    private let target: TargetWindow
    private let watcher = DispatchQueue(label: "floatpeg.video", qos: .userInitiated)
    private let checker = DispatchQueue(label: "floatpeg.page", qos: .userInteractive)

    init(video: WebVideo, target: TargetWindow) {
        self.video = video
        self.target = target
    }

    var standing: Tracking.Standing { Self.standing(of: video, in: target) }

    func adopt(_ reading: Reading) { video = reading.video }

    func check(_ report: @escaping @MainActor (Tracking.Standing) -> Void) {
        checker.async { [video, target] in
            let standing = Self.standing(of: video, in: target)
            DispatchQueue.main.async { report(standing) }
        }
    }

    func look(_ query: Query, _ report: @escaping @MainActor (Reading) -> Void) {
        watcher.async { [video, target] in
            let reading = Self.read(video, in: target, query)
            DispatchQueue.main.async { report(reading) }
        }
    }

    func handFocusToNext() {
        watcher.async { [target] in
            guard target.isInUse, let next = WindowInfo.visible().first(where: { $0.id != target.id }) else { return }
            TargetWindow.find(next)?.bringToFront()
        }
    }

    private nonisolated static func standing(of video: WebVideo, in target: TargetWindow) -> Tracking.Standing {
        #if TESTING
        if UserDefaults.standard.bool(forKey: "test-unguarded") { return .shown }
        #endif
        return switch video.presence(in: target) {
        case .shown: .shown
        case .elsewhere: .elsewhere
        case .unsure: .unsure
        case .lost: .lost(address: target.address)
        }
    }

    private nonisolated static func read(_ video: WebVideo, in target: TargetWindow, _ query: Query) -> Reading {
        var found = video
        if video.isLost {
            let current = target.address
            guard let address = query.address, current == address,
                  let again = target.webVideo(near: query.expected), target.address == address else { return Reading(answer: .lost(address: current), video: video) }
            found = again
        }
        var sight = query.isAway ? found.frameInsidePage().map { .clear($0) } ?? .away : found.look(in: target.id, of: target.pid)
        if !query.isAway, sight == .away, let other = twin(of: found, in: target, at: CGPoint(x: query.last.midX, y: query.last.midY)) {
            found = other
            sight = other.look(in: target.id, of: target.pid)
        }
        switch found.presence(in: target) {
        case .shown:
            let address = target.address
            guard found.presence(in: target) == .shown else { return Reading(answer: .unsure, video: video) }
            let settled = target.bounds == query.window ? query.window : nil
            return Reading(answer: .seen(sight, window: settled, address: address), video: found)
        case .elsewhere: return Reading(answer: .elsewhere, video: video)
        case .unsure: return Reading(answer: .unsure, video: video)
        case .lost: return Reading(answer: .lost(address: nil), video: video)
        }
    }

    private nonisolated static func twin(of video: WebVideo, in target: TargetWindow, at point: CGPoint) -> WebVideo? {
        guard ScreenSpace.topWindow(of: target.pid, at: point) == target.id,
              let other = WebVideo.at(point, pid: target.pid), other.sharesPage(with: video) else { return nil }
        return other
    }
}
