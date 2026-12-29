import CoreGraphics
import Foundation

struct World {
    struct Window: Equatable {
        var rect: CGRect
        var under: CGRect
        var pending: CGPoint?
        var isFull = false
        var leaving = 0
    }

    enum Action: CaseIterable {
        case wait, draw, lose, useWork, useFirst, useSecond, toggleFull, pinFirst, pinSecond, back, unpin, crash, launch, plug, unplug
    }

    static let one = Screens(frames: [CGRect(x: 0, y: 0, width: 2560, height: 1440)])
    static let two = Screens(frames: [CGRect(x: 0, y: 0, width: 2560, height: 1440), CGRect(x: 2560, y: 0, width: 1920, height: 1080)])
    static let homes = [CGRect(x: 80, y: 60, width: 1280, height: 860), CGRect(x: 850, y: 240, width: 1510, height: 855)]
    static let toolbars: [CGFloat] = [88, 0]
    static let moved = CGPoint(x: 60, y: 60)
    static let manyLosses = 2
    static let entering = -1
    static let step: TimeInterval = 0.5

    var screens = World.one
    var windows = World.homes.map { Window(rect: $0, under: $0) }
    var front: Int?
    var pinned: Int?
    var hiding = Hiding(inUse: false)
    var records = HiddenRecords()
    var running = true
    var losses = 0

    static func id(_ index: Int) -> UInt32 { UInt32(index + 1) }

    mutating func carry(_ orders: [Hiding.Order], _ index: Int) {
        for order in orders {
            switch order {
            case .putAway(let home):
                records.hold(Self.id(index), pid: 1, home: home)
                windows[index].pending = screens.corner
            case .move(let origin): windows[index].pending = origin
            case .focus: front = index
            case .settle: records.release(); recover()
            }
        }
    }

    mutating func recover(isRetry: Bool = false) {
        for id in records.waiting {
            let index = Int(id) - 1
            if let origin = records.rescue(id, windows[index].rect, isFull: windows[index].isFull, isRetry: isRetry, on: screens) { windows[index].pending = origin }
        }
    }

    mutating func end() {
        guard let index = pinned else { return }
        carry(hiding.end(on: screens), index)
        pinned = nil
    }

    mutating func pin(_ index: Int) {
        end()
        pinned = index
        hiding = Hiding(inUse: front == index)
        carry(hiding.tick(windows[index].rect, isFull: windows[index].isFull, inUse: front == index, elapsed: 0, on: screens), index)
    }

    mutating func deliver() {
        for index in windows.indices {
            if windows[index].isFull { windows[index].leaving = 0 }
            if windows[index].leaving > 0 {
                windows[index].pending = nil
                windows[index].leaving -= 1
                if windows[index].leaving == 0 { shrink(index) }
                continue
            }
            guard let origin = windows[index].pending else { continue }
            windows[index].pending = nil
            if !windows[index].isFull { windows[index].rect.origin = origin }
        }
    }

    mutating func draw() {
        guard let index = pinned else { return }
        carry(hiding.hide(windows[index].rect, isFull: windows[index].isFull, known: records.all[Self.id(index)]?.home, on: screens), index)
    }

    mutating func pass() {
        deliver()
        guard running else { return }
        if let index = pinned {
            carry(hiding.tick(windows[index].rect, isFull: windows[index].isFull, inUse: front == index, elapsed: Self.step, on: screens), index)
        }
        recover(isRetry: true)
    }

    mutating func shrink(_ index: Int) {
        let under = windows[index].under, screen = screens.frames[0]
        windows[index].rect = under
        if !screens.frames.contains(where: { $0.contains(under) }) {
            windows[index].rect.origin = CGPoint(x: min(under.minX, screen.maxX - under.width), y: min(under.minY, screen.maxY - under.height))
        }
    }

    mutating func toggleFull(_ index: Int) {
        if windows[index].isFull {
            windows[index].leaving = 2
        } else {
            windows[index].under = windows[index].rect
            windows[index].leaving = Self.entering
            let screen = screens.frames[0], toolbar = Self.toolbars[index]
            windows[index].rect = CGRect(x: screen.minX, y: screen.minY + toolbar, width: screen.width, height: screen.height - toolbar)
        }
        windows[index].isFull.toggle()
    }

    mutating func change(_ next: Screens) {
        for index in windows.indices where !windows[index].isFull && screens.shows(windows[index].rect) && !next.shows(windows[index].rect) {
            windows[index].rect.origin = Self.moved
        }
        screens = next
    }

    func after(_ action: Action) -> World? {
        var next = self
        switch action {
        case .wait: next.pass()
        case .draw:
            guard running, pinned != nil else { return nil }
            next.draw()
        case .lose:
            guard windows.contains(where: { $0.pending != nil }) else { return nil }
            for index in windows.indices { next.windows[index].pending = nil }
            next.losses = min(losses + 1, Self.manyLosses)
        case .useWork: next.front = nil
        case .useFirst: next.front = 0
        case .useSecond: next.front = 1
        case .toggleFull:
            guard let index = pinned ?? front, windows[index].leaving == 0 else { return nil }
            next.toggleFull(index)
        case .pinFirst, .pinSecond:
            let index = action == .pinFirst ? 0 : 1
            guard running, screens.shows(windows[index].rect), windows[index].leaving == 0 else { return nil }
            next.pin(index)
        case .back:
            guard running, let index = pinned else { return nil }
            next.carry(next.hiding.giveBack(on: screens), index)
            next.front = index
        case .unpin:
            guard running, pinned != nil else { return nil }
            next.end()
        case .crash:
            guard running else { return nil }
            next.running = false
            next.pinned = nil
            next.hiding = Hiding(inUse: false)
            next.records = HiddenRecords(records.saved)
        case .launch:
            guard !running else { return nil }
            next.deliver()
            next.running = true
            next.recover()
        case .plug: next.change(Self.two)
        case .unplug: next.change(Self.one)
        }
        return next
    }

    var key: [Int] {
        func place(_ origin: CGPoint) -> [Int] { [Int(origin.x), Int(origin.y)] }
        func home(_ home: Home) -> [Int] { place(home.origin) + [Int(home.size.width)] }
        var key = [screens.frames.count, front ?? -1, pinned ?? -1, running ? 1 : 0, losses, hiding.floating ? 1 : 0, hiding.inUse ? 1 : 0,
                   Int(hiding.pause * 2), Int(hiding.exposed * 2), Int(records.held ?? 0)]
        let exit = hiding.exit
        key += place(exit.last.origin) + [Int(exit.last.width), Int(exit.full?.width ?? 0), Int(exit.still * 2)]
        switch hiding.place {
        case .home: key += [0]
        case .overFullScreen: key += [3]
        case .away(let value): key += [1] + home(value)
        case .returning(let value): key += [2] + home(value)
        }
        for window in windows {
            key += place(window.rect.origin) + place(window.under.origin)
            key += [Int(window.rect.width), window.isFull ? 1 : 0, window.leaving]
            key += window.pending.map { [1] + place($0) } ?? [0]
        }
        for (id, record) in records.all.sorted(by: { $0.key < $1.key }) { key += [Int(id), record.misses, record.tries] + home(record.home) }
        return key
    }

    func problem() -> String? {
        for index in windows.indices {
            let window = windows[index]
            let leaves = window.pending.map { !screens.shows(CGRect(origin: $0, size: window.rect.size)) } ?? false
            if (!screens.shows(window.rect) || leaves), records.all[Self.id(index)] == nil {
                return "window \(index) is out of sight and nobody remembers where it belongs"
            }
        }
        if let held = records.held, pinned.map(Self.id) != held { return "a window that is not pinned is still held" }
        if hiding.place != .home, hiding.place != .overFullScreen, records.held == nil { return "the hidden window is not held" }
        if running, let index = pinned, case .away = hiding.place, windows[index].isFull {
            var world = self
            world.pass()
            if world.hiding.isAway { return "the browser went full screen but is still treated as hidden" }
        }
        return quit(leavingFull: false) ?? quit(leavingFull: true) ?? work() ?? browse()
    }

    private func quit(leavingFull: Bool) -> String? {
        var world = self
        if !world.running { world = world.after(.launch) ?? world }
        world.end()
        world.front = nil
        for step in 0..<12 {
            world.pass()
            if leavingFull, step == 3 { for index in windows.indices where world.windows[index].isFull { world.toggleFull(index) } }
        }
        for index in windows.indices where !world.windows[index].isFull {
            let rect = world.windows[index].rect
            if !world.screens.shows(rect) { return "after unpinning, window \(index) stays out of sight at \(rect.origin)" }
            if world.losses < Self.manyLosses, rect.size == Self.homes[index].size, ![Self.homes[index].origin, Self.moved].contains(rect.origin) {
                return "after unpinning, window \(index) is left at \(rect.origin) instead of its own place"
            }
            if world.windows[index].pending != nil { return "after unpinning, window \(index) keeps moving" }
            if !world.records.all.isEmpty, !world.windows.contains(where: \.isFull) { return "after unpinning, records are left" }
        }
        return nil
    }

    private func work() -> String? {
        guard running, let index = pinned, !windows[index].isFull else { return nil }
        var world = self
        world.front = nil
        for _ in 0..<12 { world.pass(); world.draw() }
        if world.windows[index].isFull { return nil }
        for _ in 0..<8 {
            world.pass()
            world.draw()
            guard world.hiding.isAway, !world.screens.shows(world.windows[index].rect) else { return "while working, the browser does not stay hidden" }
        }
        return nil
    }

    private func browse() -> String? {
        guard running, let index = pinned else { return nil }
        var world = self
        world.front = nil
        for _ in 0..<4 { world.pass() }
        world.front = index
        for _ in 0..<12 { world.pass(); world.draw() }
        for _ in 0..<8 {
            world.pass()
            world.draw()
            guard world.screens.shows(world.windows[index].rect) else { return "after switching to the browser, it is out of sight" }
        }
        return nil
    }

    static func spread<Input, Output>(_ inputs: ArraySlice<Input>, _ work: @escaping (Input) -> Output) -> [Output] {
        let size = 2_000, base = inputs.startIndex, count = (inputs.count + size - 1) / size
        var parts = [[Output]](repeating: [], count: count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: count) { part in
            let start = base + part * size
            let result = inputs[start..<min(start + size, inputs.endIndex)].map(work)
            lock.lock()
            parts[part] = result
            lock.unlock()
        }
        return parts.flatMap { $0 }
    }

    static func explore() -> Int {
        var layer = [World()], seen: Set<Mark> = [Mark(layer[0].key)], parents: [Int32] = [0], actions: [Action] = [.wait], first = 0
        while !layer.isEmpty {
            var next: [World] = []
            for start in stride(from: 0, to: layer.count, by: 100_000) {
                let found = spread(layer[start..<min(start + 100_000, layer.count)]) { world in
                    (world.problem(), Action.allCases.compactMap { action in world.after(action).map { (action, $0, Mark($0.key)) } })
                }
                if let bad = found.firstIndex(where: { $0.0 != nil }), let problem = found[bad].0 {
                    var steps: [String] = [], index = first + start + bad
                    while index > 0 { steps.insert("\(actions[index])", at: 0); index = Int(parents[index]) }
                    print("FAIL hiding: \(problem)\n  steps: \(steps.joined(separator: " > "))")
                    return 1
                }
                for (offset, item) in found.enumerated() {
                    for (action, world, mark) in item.1 where seen.insert(mark).inserted {
                        next.append(world)
                        parents.append(Int32(first + start + offset))
                        actions.append(action)
                    }
                }
            }
            first += layer.count
            layer = next
        }
        print("PASS hiding (all \(first) reachable states)")
        return 0
    }
}

struct Mark: Hashable {
    private let high: UInt64
    private let low: UInt64

    init(_ key: [Int]) {
        var left = Dice(state: 1), right = Dice(state: 2)
        for value in key {
            left = Dice(state: left.next() ^ UInt64(bitPattern: Int64(value)))
            right = Dice(state: right.next() ^ UInt64(bitPattern: Int64(value)))
        }
        (high, low) = (left.next(), right.next())
    }
}
