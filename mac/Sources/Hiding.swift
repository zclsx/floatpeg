import CoreGraphics
import Foundation

struct Screens: Equatable {
    static let visibleEdge: CGFloat = 60
    let frames: [CGRect]

    var corner: CGPoint {
        let last = frames.max { $0.maxX < $1.maxX } ?? .zero
        return CGPoint(x: last.maxX - 1, y: last.maxY - 1)
    }

    func shows(_ window: CGRect) -> Bool {
        frames.contains {
            let seen = $0.intersection(window)
            return seen.width >= Self.visibleEdge && seen.height >= Self.visibleEdge
        }
    }
}

struct Home: Equatable {
    let origin: CGPoint
    let size: CGSize

    init(_ window: CGRect) {
        origin = window.origin
        size = window.size
    }

    func landing(on screens: Screens) -> CGPoint {
        guard !screens.shows(CGRect(origin: origin, size: size)), let main = screens.frames.first else { return origin }
        return CGPoint(x: main.minX + Screens.visibleEdge, y: main.minY + Screens.visibleEdge)
    }

    func isReached(by window: CGRect, on screens: Screens) -> Bool {
        let goal = landing(on: screens)
        return abs(window.minX - goal.x) < 2 && abs(window.minY - goal.y) < 2
    }
}

struct FullScreenExit: Equatable {
    static let settling: TimeInterval = 0.4
    static let patience: TimeInterval = 2
    private(set) var full: CGRect?
    private(set) var last = CGRect.zero
    private(set) var still: TimeInterval = 0

    var isSettled: Bool { full == nil }

    mutating func see(_ window: CGRect, isFull: Bool, elapsed: TimeInterval) {
        guard !isFull else {
            full = window
            last = window
            still = 0
            return
        }
        guard let full else { return }
        still = window == last ? still + elapsed : 0
        last = window
        if still >= (window == full ? Self.patience : Self.settling) { self = FullScreenExit() }
    }
}

struct Hiding: Equatable {
    enum Place: Equatable { case home, overFullScreen, away(Home), returning(Home) }
    enum Order: Equatable { case putAway(Home), move(CGPoint), focus, settle }

    static let exposedLimit: TimeInterval = 1.5
    static let returnPause: TimeInterval = 1
    static let returnLimit: TimeInterval = 2
    private(set) var place = Place.home
    private(set) var floating = true
    private(set) var inUse: Bool
    private(set) var pause: TimeInterval = 0
    private(set) var exposed: TimeInterval = 0
    private(set) var exit = FullScreenExit()

    init(inUse: Bool) { self.inUse = inUse }

    var isAway: Bool {
        switch place {
        case .away, .overFullScreen: true
        case .home, .returning: false
        }
    }

    mutating func hide(_ window: CGRect, isFull: Bool, known: Home?, on screens: Screens) -> [Order] {
        guard floating, place == .home, screens.shows(window) else { return [] }
        guard !isFull else {
            place = .overFullScreen
            return []
        }
        guard exit.isSettled else { return [] }
        let home = known ?? Home(window)
        place = .away(home)
        exposed = 0
        return [.putAway(home)]
    }

    mutating func giveBack(on screens: Screens) -> [Order] {
        floating = false
        pause = Self.returnPause
        if place == .overFullScreen { place = .home }
        guard case .away(let home) = place else { return [] }
        place = .returning(home)
        exposed = 0
        return [.move(home.landing(on: screens))]
    }

    mutating func end(on screens: Screens) -> [Order] {
        let last = place
        floating = false
        place = .home
        switch last {
        case .home, .overFullScreen: return []
        case .away(let home), .returning(let home): return [.move(home.landing(on: screens)), .settle]
        }
    }

    mutating func tick(_ window: CGRect, isFull: Bool, inUse now: Bool, elapsed: TimeInterval, on screens: Screens) -> [Order] {
        defer { inUse = now }
        exit.see(window, isFull: isFull, elapsed: elapsed)
        pause = max(0, pause - elapsed)
        if now, !inUse, floating { return giveBack(on: screens) }
        if !now, pause == 0 { floating = true }
        switch place {
        case .home: return []
        case .overFullScreen:
            if !isFull { place = .home }
            return []
        case .away(let home): return isFull ? giveBack(on: screens) + [.focus] : watch(window, home, elapsed, screens)
        case .returning(let home):
            let isShown = !isFull && screens.shows(window)
            guard isShown, home.isReached(by: window, on: screens) || exposed >= Self.returnLimit else {
                exposed = isShown ? exposed + elapsed : 0
                return isFull ? [] : [.move(home.landing(on: screens))]
            }
            place = .home
            return [.settle]
        }
    }

    private mutating func watch(_ window: CGRect, _ home: Home, _ elapsed: TimeInterval, _ screens: Screens) -> [Order] {
        guard screens.shows(window) else {
            exposed = 0
            return []
        }
        exposed += elapsed
        guard exposed > Self.exposedLimit else { return [] }
        exposed = 0
        return [.putAway(home)]
    }
}

struct FocusLoan: Equatable {
    static let grace: TimeInterval = 1
    private(set) var owner: UInt32?
    private var deadline: TimeInterval?

    var isReturning: Bool { deadline != nil }

    mutating func take(from current: UInt32?) {
        owner = owner ?? current
        deadline = nil
    }

    mutating func giveBack(at now: TimeInterval) -> Bool {
        guard owner != nil, deadline == nil else { return false }
        deadline = now + Self.grace
        return true
    }

    mutating func counts(inUse: Bool, at now: TimeInterval) -> Bool {
        guard owner != nil else { return inUse }
        guard let deadline, !inUse || now >= deadline else { return false }
        self = FocusLoan()
        return inUse
    }
}

struct HiddenRecords: Equatable {
    struct Record: Equatable {
        let pid: Int32
        let home: Home
        var misses = 0
        var tries = 0
    }

    static let patience = 10
    static let mostTries = 4
    private(set) var all: [UInt32: Record] = [:]
    private(set) var held: UInt32?

    init(_ saved: [[Int]] = []) {
        for row in saved where row.count == 6 {
            let window = CGRect(x: row[2], y: row[3], width: row[4], height: row[5])
            all[UInt32(row[0])] = Record(pid: Int32(row[1]), home: Home(window))
        }
    }

    var saved: [[Int]] {
        all.sorted { $0.key < $1.key }.map { id, record in
            let home = record.home
            return [Int(id), Int(record.pid), Int(home.origin.x), Int(home.origin.y), Int(home.size.width), Int(home.size.height)]
        }
    }

    var waiting: [UInt32] { all.keys.filter { $0 != held }.sorted() }

    mutating func hold(_ id: UInt32, pid: Int32, home: Home) {
        all[id] = Record(pid: pid, home: home)
        held = id
    }

    mutating func release() { held = nil }

    mutating func rescue(_ id: UInt32, _ window: CGRect?, isFull: Bool, isRetry: Bool, on screens: Screens) -> CGPoint? {
        guard var record = all[id], id != held else { return nil }
        guard let window else {
            record.misses += isRetry ? 1 : 0
            all[id] = record.misses < Self.patience ? record : nil
            return nil
        }
        record.misses = 0
        let isShown = !isFull && screens.shows(window)
        if isShown, record.home.isReached(by: window, on: screens) || record.tries >= Self.mostTries {
            all[id] = nil
            return nil
        }
        record.tries = isShown ? record.tries + (isRetry ? 1 : 0) : 0
        all[id] = record
        return isFull ? nil : record.home.landing(on: screens)
    }
}
