import Foundation

struct CapturePace {
    static let full: Int32 = 60
    static let still: Int32 = 10
    static let hidden: Int32 = 1
    static let patience: TimeInterval = 2
    static let tolerance = 4

    var isHidden = false
    private var samples: [Int: [UInt32]] = [:]
    private var changedAt = -TimeInterval.infinity

    mutating func saw(_ samples: [UInt32], phase: Int, at now: TimeInterval) {
        guard !samples.isEmpty, Self.differ(samples, self.samples[phase] ?? []) else { return }
        self.samples[phase] = samples
        changedAt = now
    }

    private static func differ(_ new: [UInt32], _ old: [UInt32]) -> Bool {
        guard new.count == old.count else { return true }
        for (new, old) in zip(new, old) where new != old {
            for shift: UInt32 in [0, 8, 16, 24] {
                let gap = Int(new >> shift & 0xFF) - Int(old >> shift & 0xFF)
                if abs(gap) > tolerance { return true }
            }
        }
        return false
    }

    mutating func wake(at now: TimeInterval) { changedAt = now }

    func rate(at now: TimeInterval) -> Int32 {
        #if TESTING
        if UserDefaults.standard.bool(forKey: "test-fixed-rate") { return Self.full }
        #endif
        if isHidden { return Self.hidden }
        return now - changedAt < Self.patience ? Self.full : Self.still
    }
}
