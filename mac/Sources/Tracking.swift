import CoreGraphics
import Foundation

struct Tracking: Equatable {
    enum Sight: Equatable {
        case clear(CGRect), away, unknown(CGRect)

        var frame: CGRect? {
            switch self {
            case .clear(let frame), .unknown(let frame): frame
            case .away: nil
            }
        }
    }

    enum Standing: Equatable { case shown, elsewhere, lost(address: String?), unsure }
    enum Candidate: Equatable { case samePage, refound(before: String?, after: String?), stranger }
    enum Answer: Equatable {
        case seen(Sight, window: CGRect?, address: String?)
        case elsewhere
        case lost(address: String?)
        case unsure
    }
    enum Effect: Equatable { case adopt, blank, rebuildPages, retake }
    enum Verdict: Equatable { case accept, refuse, retake }
    enum Picture: Equatable { case curtain, hold, show(CGRect) }

    struct Check: Equatable { let address: String? }

    struct Scene: Equatable {
        let window: CGRect
        let isAway: Bool
        let isReturning: Bool
        let isMoving: Bool
        let now: TimeInterval
    }

    static let repaint: TimeInterval = 0.3
    static let rebuilding: TimeInterval = 5
    private(set) var address: String?
    private(set) var sight: Sight
    private(set) var lastFrame: CGRect
    private(set) var lastOrigin: CGPoint
    private(set) var seenWindow: CGRect
    private(set) var isSteady = true
    private(set) var holdsCrop = false
    private(set) var crop: CGRect?
    private(set) var lostSince: TimeInterval?
    private(set) var hasLeft = false
    private(set) var trustedFrom: TimeInterval = 0
    private(set) var isAsking = false

    init(video: CGRect, window: CGRect, address: String?) {
        self.address = address
        sight = .clear(video)
        lastFrame = video
        lastOrigin = window.origin
        seenWindow = window
    }

    func expected(in window: CGRect) -> CGRect {
        lastFrame.offsetBy(dx: window.minX - lastOrigin.x, dy: window.minY - lastOrigin.y)
    }

    func mayAdopt(_ candidate: Candidate) -> Bool {
        switch candidate {
        case .samePage: true
        case .refound(let before, let after): isBound(to: before) && isBound(to: after)
        case .stranger: false
        }
    }

    func allowsInput(_ standing: Standing) -> Bool { sight != .away && isSame(standing) }

    func check() -> Check { Check(address: address) }

    mutating func judge(_ check: Check, _ standing: Standing, at now: TimeInterval) -> Verdict {
        guard check.address == address else { return .retake }
        if isGone(standing) {
            hasLeft = true
            leave()
            return .refuse
        }
        let isCertain = isSame(standing)
        if isCertain, !hasLeft { return .accept }
        hasLeft = !isCertain
        trustedFrom = now + Self.repaint
        return .retake
    }

    mutating func ask() -> Bool {
        defer { isAsking = true }
        return !isAsking
    }

    mutating func receive(_ answer: Answer, in scene: Scene) -> [Effect] {
        isAsking = false
        switch answer {
        case .unsure: return []
        case .elsewhere:
            lostSince = nil
            guard !scene.isReturning else { return [] }
            hasLeft = true
            leave()
            return []
        case .lost(let latest):
            guard !scene.isReturning else { return [] }
            let isNew = lostSince == nil, since = lostSince ?? scene.now
            lostSince = since
            if isOther(latest) || scene.now - since > Self.rebuilding { leave() }
            return isNew ? [.rebuildPages] : []
        case .seen(let latest, let window, let address):
            lostSince = nil
            guard !scene.isReturning else { return [] }
            guard let window, !scene.isMoving else {
                isSteady = false
                return []
            }
            return see(latest, in: window, address: address, isAway: scene.isAway)
        }
    }

    mutating func parked() {
        holdsCrop = true
        lostSince = nil
    }

    mutating func picture(in scene: Scene, fits: Bool) -> Picture {
        guard let frame = sight.frame else {
            crop = nil
            return .curtain
        }
        guard fits else { return .hold }
        if isSteady, scene.window == seenWindow { crop = FloatShape.crop(of: frame, in: scene.window) } else if !scene.isAway || !holdsCrop { return .hold }
        return crop.map { .show($0) } ?? .hold
    }

    private mutating func see(_ latest: Sight, in window: CGRect, address: String?, isAway: Bool) -> [Effect] {
        let previous = sight, before = seenWindow
        isSteady = latest == .away || (latest.frame == previous.frame && window == before)
        let hasMoved = !isAway && !isSteady && previous.frame != nil && offset(latest.frame, window) != offset(previous.frame, before)
        if isSteady { holdsCrop = false }
        seenWindow = window
        self.address = address ?? self.address
        let effects: [Effect] = [.adopt] + (hasMoved ? [.blank] : []) + (hasLeft && latest != .away ? [.retake] : [])
        if case .unknown(let frame) = latest, previous == .away, frame == lastFrame { return effects }
        sight = latest
        if !isAway, case .clear(let frame) = latest { (lastFrame, lastOrigin) = (frame, window.origin) }
        return effects
    }

    private mutating func leave() {
        guard sight != .away else { return }
        isSteady = true
        holdsCrop = false
        sight = .away
    }

    private func isBound(to other: String?) -> Bool { other != nil && other == address }

    private func isOther(_ other: String?) -> Bool { other != nil && other != address }

    private func isSame(_ standing: Standing) -> Bool {
        switch standing {
        case .shown: true
        case .elsewhere, .unsure: false
        case .lost(let latest): isBound(to: latest)
        }
    }

    private func isGone(_ standing: Standing) -> Bool {
        switch standing {
        case .shown, .unsure: false
        case .elsewhere: true
        case .lost(let latest): isOther(latest)
        }
    }

    private func offset(_ frame: CGRect?, _ window: CGRect) -> CGRect? { frame?.offsetBy(dx: -window.minX, dy: -window.minY) }
}
