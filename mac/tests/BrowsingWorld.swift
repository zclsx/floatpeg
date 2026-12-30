import CoreGraphics
import Foundation

struct BrowsingWorld {
    enum Page: Int { case original, foreign, twin }

    enum Action: CaseIterable {
        case wait, longWait, frame, startCheck, readCheck, endCheck, ask, read, endLook
        case openTwin, openOriginal, visit, visitAndDiscard, goBack, nextEpisode, dropTree, park, stall, hang
    }

    enum Look: Equatable {
        case idle, asked, addressed(String?), found, named(String?)
        case ready(Tracking.Answer, adopts: Page?)
    }

    static let window = CGRect(x: 2559, y: 1339, width: 1280, height: 860)
    static let video = CGRect(x: 2575, y: 1500, width: 873, height: 491)
    static let step: TimeInterval = 0.15

    var tracking = Tracking(video: BrowsingWorld.video, window: BrowsingWorld.window, address: "a0")
    var now: TimeInterval = 100
    var isOnTwin = false
    var tab = Page.original
    var episode = 0
    var bound = Page.original
    var isAlive = true
    var isDescribed = true
    var isStalled = false
    var isHung = false
    var pixels = Page.original
    var isRepainting = false
    var waiting: Page? = .original
    var checking: Page?
    var check = Tracking.Check(address: nil)
    var standing: Tracking.Standing?
    var wantsFrame = false
    var look = Look.idle
    var pending: Page?
    var movedInLook = false
    var movedInCheck = false
    var hasPicture = false
    var fault: String?

    var front: Page { isOnTwin ? .twin : tab }

    var address: String? {
        guard !isStalled else { return nil }
        return switch front {
        case .original: "a\(episode)"
        case .foreign: "f"
        case .twin: "b"
        }
    }

    var view: Tracking.Standing {
        if isHung { return .unsure }
        if isStalled { return .lost(address: nil) }
        return isAlive ? (bound == front ? .shown : .elsewhere) : .lost(address: address)
    }

    var scene: Tracking.Scene { Tracking.Scene(window: Self.window, isAway: true, isReturning: false, isMoving: false, now: now) }

    mutating func pass(_ time: TimeInterval) {
        now += time
        if isRepainting { paint() }
        if wantsFrame, now >= tracking.trustedFrom { (wantsFrame, waiting) = (false, pixels) }
    }

    mutating func paint() { (pixels, waiting, isRepainting) = (front, front, false) }

    mutating func startCheck() { (checking, waiting, standing, movedInCheck, check) = (waiting, nil, nil, false, tracking.check()) }

    mutating func endCheck() {
        guard let checking, let standing else { return }
        self.checking = nil
        self.standing = nil
        switch tracking.judge(check, standing, at: now) {
        case .accept:
            hasPicture = true
            if checking != .original { fault = "a picture of \(checking) is shown" }
        case .refuse: if standing == .unsure { fault = "one unanswered check blanks the float" }
        case .retake: (waiting, wantsFrame) = (nil, true)
        }
    }

    mutating func read() {
        switch look {
        case .idle, .ready: break
        case .asked:
            guard case .lost = view else { return look = .found }
            look = .addressed(address)
        case .addressed(let before):
            let candidate = Tracking.Candidate.refound(before: before, after: address)
            guard !isStalled, isDescribed, tracking.mayAdopt(candidate) else { return look = .ready(.lost(address: before), adopts: nil) }
            pending = front
            look = .found
        case .found:
            switch seen {
            case .shown: look = .named(address)
            case .elsewhere: look = .ready(.elsewhere, adopts: nil)
            case .unsure: look = .ready(.unsure, adopts: nil)
            case .lost(let address): look = .ready(.lost(address: address), adopts: nil)
            }
        case .named(let name):
            switch seen {
            case .shown: look = .ready(.seen(.clear(Self.video), window: Self.window, address: name), adopts: pending)
            case .elsewhere: look = .ready(.elsewhere, adopts: nil)
            case .unsure: look = .ready(.unsure, adopts: nil)
            case .lost(let address): look = .ready(.lost(address: address), adopts: nil)
            }
        }
    }

    var seen: Tracking.Standing {
        guard let pending else { return view }
        if isHung { return .unsure }
        return isStalled ? .lost(address: nil) : pending == front ? .shown : .elsewhere
    }

    mutating func endLook() {
        guard case .ready(let answer, let page) = look else { return }
        look = .idle
        pending = nil
        for effect in tracking.receive(answer, in: scene) {
            switch effect {
            case .adopt: if let page { (bound, isAlive) = (page, true) }
            case .rebuildPages: isDescribed = true
            case .retake: wantsFrame = true
            case .blank: fault = "a hidden window blanks the float"
            }
        }
    }

    var isNoticed: Bool { pixels == .original || front == .original || tracking.hasLeft }

    mutating func move(_ change: (inout BrowsingWorld) -> Void) -> Bool {
        guard !(look != .idle && movedInLook), !(checking != nil && movedInCheck) else { return false }
        guard isNoticed else { return false }
        change(&self)
        (movedInLook, movedInCheck, isRepainting) = (true, true, true)
        return true
    }

    func after(_ action: Action) -> BrowsingWorld? {
        var next = self
        switch action {
        case .wait: next.pass(Self.step)
        case .longWait: next.pass(Tracking.rebuilding + 1)
        case .frame: next.waiting = pixels
        case .startCheck:
            guard checking == nil, waiting != nil, now >= tracking.trustedFrom else { return nil }
            next.startCheck()
        case .readCheck:
            guard checking != nil, standing == nil else { return nil }
            next.standing = view
        case .endCheck:
            guard standing != nil else { return nil }
            next.endCheck()
        case .ask:
            guard look == .idle else { return nil }
            guard next.tracking.ask() else {
                next.fault = "the page can never be asked again"
                return next
            }
            (next.look, next.movedInLook) = (.asked, false)
        case .read:
            if look == .idle { return nil }
            if case .ready = look { return nil }
            next.read()
        case .endLook:
            guard case .ready = look else { return nil }
            next.endLook()
        case .openTwin: guard !isOnTwin, next.move({ $0.isOnTwin = true }) else { return nil }
        case .openOriginal: guard isOnTwin, next.move({ $0.isOnTwin = false }) else { return nil }
        case .visit: guard front == .original, next.move({ $0.tab = .foreign }) else { return nil }
        case .visitAndDiscard: guard front == .original, next.move({ ($0.tab, $0.isAlive) = (.foreign, false) }) else { return nil }
        case .goBack: guard front == .foreign, next.move({ $0.tab = .original }) else { return nil }
        case .nextEpisode:
            guard front == .original, episode == 0 else { return nil }
            (next.episode, next.isRepainting) = (1, true)
        case .dropTree:
            guard isAlive, pending == nil else { return nil }
            next.isAlive = false
        case .park:
            guard pending == nil else { return nil }
            (next.isAlive, next.isDescribed) = (false, false)
            next.tracking.parked()
        case .stall:
            guard !isHung else { return nil }
            next.isStalled.toggle()
        case .hang:
            guard !isStalled else { return nil }
            next.isHung.toggle()
        }
        return next
    }

    func problem() -> String? {
        if let fault { return fault }
        if bound != .original { return "the float now belongs to \(bound)" }
        if isHung, tracking.allowsInput(view) { return "clicks and keys are sent while the browser does not answer" }
        if front != .original, tracking.allowsInput(view) { return "\(front) would receive clicks and keys" }
        if tracking.sight == .away, case .show = probe() { return "a page that was left is still shown" }
        return recovers()
    }

    private func probe() -> Tracking.Picture {
        var copy = tracking
        return copy.picture(in: scene, fits: true)
    }

    private func recovers() -> String? {
        guard isNoticed else { return nil }
        var world = self
        if world.front != .original { world.isRepainting = true }
        (world.isOnTwin, world.tab, world.isStalled, world.isHung) = (false, .original, false, false)
        guard world.isAlive || world.tracking.address == world.address else { return nil }
        for _ in 0..<8 {
            world.pass(Self.step)
            for _ in 0..<2 {
                if world.checking == nil, world.waiting != nil, world.now >= world.tracking.trustedFrom { world.startCheck() }
                if world.checking != nil, world.standing == nil { world.standing = world.view }
                world.endCheck()
            }
            if world.look == .idle, world.tracking.ask() { world.look = .asked }
            for _ in 0..<5 { world.read() }
            world.endLook()
        }
        if let fault = world.fault { return "coming back: \(fault)" }
        guard case .show(let crop) = world.probe() else { return "coming back leaves the float black" }
        guard world.hasPicture else { return "coming back leaves the float without a picture" }
        guard crop == FloatShape.crop(of: Self.video, in: Self.window) else { return "coming back shows the wrong part" }
        return world.tracking.allowsInput(world.view) ? nil : "coming back leaves the controls dead"
    }

    var key: UInt64 {
        var key: UInt64 = 0
        func add(_ value: Int, _ size: Int) {
            precondition(0..<size ~= value)
            key = key * UInt64(size) + UInt64(value)
        }
        func add(_ values: Bool...) { for value in values { add(value ? 1 : 0, 2) } }
        func add(_ page: Page?) { add(page.map { $0.rawValue + 1 } ?? 0, 4) }
        func code(_ text: String?) -> Int { text.map { ["a0": 1, "a1": 2, "f": 3, "b": 4][$0]! } ?? 0 }
        func code(_ standing: Tracking.Standing?) -> Int {
            switch standing {
            case nil: 0
            case .shown: 1
            case .elsewhere: 2
            case .lost(let address): 3 + code(address)
            case .unsure: 8
            }
        }
        func add(look kind: Int, _ answer: Int = 0) {
            add(kind, 6)
            add(answer, 12)
        }
        add(isOnTwin, isAlive, isDescribed, isStalled, wantsFrame, hasPicture, isRepainting, isHung)
        add(movedInLook && look != .idle, movedInCheck && checking != nil)
        add(tracking.sight == .away, tracking.isSteady, tracking.holdsCrop, tracking.crop != nil, tracking.hasLeft, tracking.isAsking)
        add(tab)
        add(episode, 2)
        add(bound)
        add(pixels)
        add(waiting)
        add(checking)
        add(pending)
        add(code(standing), 9)
        add(checking == nil ? 0 : code(check.address), 5)
        add(code(tracking.address), 5)
        add(tracking.lostSince.map { now - $0 > Tracking.rebuilding ? 2 : 1 } ?? 0, 3)
        add(Int((max(0, tracking.trustedFrom - now) / Self.step - 0.001).rounded(.up)), 3)
        switch look {
        case .idle: add(look: 0)
        case .asked: add(look: 1)
        case .addressed(let name): add(look: 2, code(name))
        case .found: add(look: 3)
        case .named(let name): add(look: 4, code(name))
        case .ready(let answer, let page):
            switch answer {
            case .unsure: add(look: 5, 11)
            case .elsewhere: add(look: 5)
            case .lost(let name): add(look: 5, 1 + code(name))
            case .seen(_, _, let name): add(look: 5, 6 + code(name))
            }
            add(page)
        }
        return key
    }

    static func explore() -> Int {
        var layer = [BrowsingWorld()], seen: Set<UInt64> = [layer[0].key], parents: [Int32] = [0], actions: [Action] = [.wait], first = 0
        while !layer.isEmpty {
            var next: [BrowsingWorld] = []
            for start in stride(from: 0, to: layer.count, by: 100_000) {
                let part = layer[start..<min(start + 100_000, layer.count)]
                let found = World.spread(part) { world in
                    (world.problem(), Action.allCases.compactMap { action in world.after(action).map { (action, $0, $0.key) } })
                }
                if let bad = found.firstIndex(where: { $0.0 != nil }), let problem = found[bad].0 {
                    var steps: [String] = [], index = first + start + bad
                    while index > 0 { steps.insert("\(actions[index])", at: 0); index = Int(parents[index]) }
                    print("FAIL browsing: \(problem)\n  steps: \(steps.joined(separator: " > "))")
                    return 1
                }
                for (offset, item) in found.enumerated() {
                    for (action, world, key) in item.1 where seen.insert(key).inserted {
                        next.append(world)
                        parents.append(Int32(first + start + offset))
                        actions.append(action)
                    }
                }
            }
            first += layer.count
            layer = next
        }
        print("PASS browsing (all \(first) reachable states)")
        return 0
    }
}
