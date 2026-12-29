import CoreGraphics
import Foundation

struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func number(_ range: ClosedRange<Int>) -> CGFloat { CGFloat(Int.random(in: range, using: &self)) }
}

@main
struct LogicTests {
    static var failures = 0

    static func check(_ name: String, runs: Int = 20_000, _ body: (inout Dice) -> String?) {
        for run in 0..<runs {
            var dice = Dice(state: UInt64(run))
            if let problem = body(&dice) {
                failures += 1
                return print("FAIL \(name) [seed \(run)]: \(problem)")
            }
        }
        print("PASS \(name) (\(runs) random cases)")
    }

    static func main() {
        checkShapes()
        checkRecords()
        failures += World.explore()
        print(failures == 0 ? "PASS all" : "FAILED \(failures)")
        exit(failures == 0 ? 0 : 1)
    }

    static func checkShapes() {
        check("capture slows down only when nothing changes or the float is hidden") { dice in
            var pace = CapturePace(), now = 100.0, changed = -Double.infinity, seen: [Int: Int] = [:], hidden = false
            for _ in 0..<30 {
                now += Double(dice.number(0...800)) / 1000
                let step = Int(dice.number(0...9))
                if step < 7 {
                    let level = Int(dice.number(0...20)), phase = Int(dice.number(0...2))
                    if seen[phase].map({ abs(level - $0) > CapturePace.tolerance }) ?? true { (seen[phase], changed) = (level, now) }
                    pace.saw([0xFF00_0000, UInt32(level) << 16], phase: phase, at: now)
                    pace.saw([], phase: phase, at: now)
                } else if step < 9 {
                    changed = now
                    pace.wake(at: now)
                } else {
                    hidden.toggle()
                    pace.isHidden = hidden
                }
                let expected = hidden ? CapturePace.hidden : now - changed < CapturePace.patience ? CapturePace.full : CapturePace.still
                if pace.rate(at: now) != expected { return "\(now) changed \(changed) hidden \(hidden) gives \(pace.rate(at: now))" }
            }
            return nil
        }
        check("capture gives up only after repeated failures close together") { dice in
            var restarts = CaptureRestarts(), now = 100.0, run = 0
            for _ in 0..<30 {
                let gap = dice.number(0...3) < 2 ? dice.number(1...60) : dice.number(61...9000)
                now += gap
                run = gap > CaptureRestarts.calm ? 1 : run + 1
                if restarts.allows(at: now) != (run <= CaptureRestarts.most) { return "failure \(run) after \(gap)" }
            }
            return nil
        }
        check("resizing any number of times keeps the shape") { dice in
            let ratio = dice.number(300...1000) / 1000, start = dice.number(200...1700)
            var frame = CGRect(x: 0, y: 0, width: start, height: (start * ratio).rounded())
            for _ in 0..<30 {
                frame = FloatShape.resized(frame, by: CGPoint(x: dice.number(-900...900), y: dice.number(-900...900)), ratio: ratio, largest: 2560)
                if abs(frame.height - frame.width * ratio) > 0.5 { return "\(frame) ratio \(ratio)" }
                if frame.width < 200 || frame.width > 2560 || frame.origin != .zero { return "\(frame)" }
            }
            return nil
        }
        check("switching the player shape back restores the float") { dice in
            let wide = dice.number(300...560) / 1000, normal = dice.number(561...1000) / 1000, width = dice.number(200...1700)
            let start = CGRect(x: dice.number(0...500), y: dice.number(0...500), width: width, height: (width * normal).rounded())
            let theater = FloatShape.fitted(start, ratio: wide, top: 3000) ?? start
            let back = FloatShape.fitted(theater, ratio: normal, top: 3000) ?? theater
            return abs(back.height - start.height) <= 1 && back.origin == start.origin && back.width == start.width ? nil : "\(start) -> \(back)"
        }
        check("fitting never pushes the float above the screen") { dice in
            let top = dice.number(700...1400), height = dice.number(120...600)
            let frame = CGRect(x: 0, y: top - height - dice.number(0...80), width: dice.number(200...1000), height: height)
            guard let fitted = FloatShape.fitted(frame, ratio: dice.number(300...1500) / 1000, top: top) else { return nil }
            return fitted.maxY <= top ? nil : "\(frame) -> \(fitted) top \(top)"
        }
        check("a remembered float comes back whole, in shape and on screen") { dice in
            let screens = [CGRect(x: 0, y: 0, width: dice.number(1000...2560), height: dice.number(700...1440)), CGRect(x: 2560, y: dice.number(-400...400), width: dice.number(1000...1920), height: dice.number(700...1080))]
            let saved = CGRect(x: dice.number(-1500...5000), y: dice.number(-1500...2500), width: dice.number(200...2560), height: dice.number(80...1440)), ratio = dice.number(40...180) / 100
            guard let place = FloatShape.restored(saved, ratio: ratio, screens: screens) else {
                return screens.contains { let part = $0.intersection(saved); return part.width >= 60 && part.height >= 60 } ? "\(saved) forgotten" : nil
            }
            guard screens.contains(where: { $0.contains(place) }) else { return "\(saved) ratio \(ratio) lands at \(place)" }
            guard abs(place.height - place.width * ratio) <= 1 else { return "\(place) loses ratio \(ratio)" }
            let fits = screens.contains { $0.contains(CGRect(x: saved.minX, y: saved.minY, width: saved.width, height: (saved.width * ratio).rounded(.down))) }
            return fits && (place.origin != saved.origin || place.width != saved.width) ? "\(saved) moved to \(place)" : nil
        }
        check("a click on the float lands on the same spot of the player") { dice in
            let window = CGRect(x: dice.number(-500...3000), y: dice.number(-300...2000), width: dice.number(500...2500), height: dice.number(400...1400))
            let size = CGSize(width: dice.number(240...Int(window.width)), height: dice.number(135...Int(window.height)))
            let video = CGRect(x: window.minX + dice.number(0...Int(window.width - size.width)), y: window.minY + dice.number(0...Int(window.height - size.height)), width: size.width, height: size.height)
            guard let crop = FloatShape.crop(of: video, in: window) else { return "no crop \(video) in \(window)" }
            let float = CGSize(width: dice.number(200...1700), height: dice.number(113...900))
            let click = CGPoint(x: dice.number(0...Int(float.width)), y: dice.number(0...Int(float.height)))
            let point = FloatShape.point(at: FloatShape.place(of: click, in: float), in: crop, of: window.size)
            let expected = CGPoint(x: video.minX - window.minX + click.x / float.width * video.width,
                                   y: video.minY - window.minY + (1 - click.y / float.height) * video.height)
            return hypot(point.x - expected.x, point.y - expected.y) < 0.01 ? nil : "\(click) -> \(point), expected \(expected)"
        }
        check("the whole letterboxed player is used, page sections are not") { dice in
            let video = CGRect(x: dice.number(100...900), y: dice.number(60...500), width: dice.number(400...1100), height: dice.number(240...620))
            let bars = dice.number(3...Int(video.width * 0.45))
            guard FloatShape.isPlayer(video.insetBy(dx: -bars, dy: 0), around: video) else { return "side bars \(bars) of \(video)" }
            guard FloatShape.isPlayer(video.insetBy(dx: 0, dy: -dice.number(3...Int(video.height * 0.45))), around: video) else { return "top bars" }
            let titled = CGRect(x: video.minX, y: video.minY, width: video.width, height: video.height + dice.number(8...200))
            return FloatShape.isPlayer(titled, around: video) ? "accepted title below" : nil
        }
        check("the resize corner reaches the edge and never covers the player controls") { dice in
            let size = CGSize(width: dice.number(200...1700), height: 0), full = CGSize(width: size.width, height: max(84, (size.width * 0.42).rounded()))
            guard FloatShape.part(at: CGPoint(x: full.width, y: full.height), in: full) == .corner else { return "edge \(full)" }
            let low = CGPoint(x: dice.number(0...Int(full.width)), y: full.height * 0.15)
            return FloatShape.part(at: low, in: full) == .controls ? nil : "\(low) in \(full)"
        }
    }

    static func checkRecords() {
        check("using the float never counts as switching to the video and focus goes back to its first owner") { dice in
            var loan = FocusLoan(), now: TimeInterval = 0, owner: UInt32?, returned: TimeInterval?
            for _ in 0..<40 {
                now += Double(dice.number(1...6)) / 8
                switch Int(dice.number(0...3)) {
                case 0:
                    let sibling: UInt32? = dice.number(0...2) == 0 ? nil : UInt32(dice.number(1...3))
                    loan.take(from: sibling)
                    owner = owner ?? sibling
                    returned = nil
                case 1:
                    let starts = loan.giveBack(at: now)
                    guard starts == (owner != nil && returned == nil) else { return "gave back \(starts) owner \(owner ?? 0)" }
                    if starts { returned = now }
                default:
                    let focused = dice.number(0...1) == 1, counted = loan.counts(inUse: focused, at: now)
                    if owner != nil, let since = returned, !focused || now - since >= FocusLoan.grace { (owner, returned) = (nil, nil) }
                    guard counted == (focused && owner == nil) else { return "focused \(focused) counted \(counted) owner \(owner ?? 0)" }
                }
                guard loan.owner == owner, loan.isReturning == (owner != nil && returned != nil) else { return "\(loan) expected \(owner ?? 0)" }
            }
            return nil
        }
        check("saved windows survive a restart") { dice in
            var records = HiddenRecords()
            for id in 1...UInt32(dice.number(1...6)) {
                records.hold(id, pid: 7, home: Home(CGRect(x: dice.number(-900...3000), y: dice.number(-900...3000), width: dice.number(200...2560), height: dice.number(120...1440))))
            }
            records.release()
            let loaded = HiddenRecords(records.saved)
            return loaded == records ? nil : "\(records) != \(loaded)"
        }
        check("a window always comes back somewhere visible") { dice in
            let screens = Screens(frames: [CGRect(x: 0, y: 0, width: dice.number(1200...2560), height: dice.number(800...1440))])
            let window = CGRect(x: dice.number(-6000...6000), y: dice.number(-3000...3000), width: dice.number(200...3000), height: dice.number(120...2000))
            let landing = Home(window).landing(on: screens)
            return screens.shows(CGRect(origin: landing, size: window.size)) ? nil : "\(window) lands at \(landing)"
        }
    }
}
