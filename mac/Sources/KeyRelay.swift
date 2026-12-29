import AppKit

@MainActor
final class KeyRelay {
    private static let mark: Int64 = 0x466C6F6174
    private static let quiet: TimeInterval = 0.02
    private static let longest: TimeInterval = 1
    private var kept: [(time: TimeInterval, event: CGEvent)] = []
    private var isHolding = false
    private var round = 0
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var monitor: Any?

    func start() {
        let kinds: [CGEventType] = [.keyDown, .keyUp]
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: kinds.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) },
            callback: { _, _, event, owner in
                guard let owner else { return Unmanaged.passUnretained(event) }
                let relay = Unmanaged<KeyRelay>.fromOpaque(owner).takeUnretainedValue()
                let isKept = MainActor.assumeIsolated { relay.hold(event) }
                return isKept ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard NSApp.keyWindow == nil, let self, event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Self.mark else { return event }
            keep(event)
            if !isHolding { deliver() }
            return nil
        }
    }

    func stop() {
        listen(false)
        kept = []
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        (monitor, source, tap) = (nil, nil, nil)
    }

    func hold() {
        round += 1
        listen(true)
    }

    func keep(_ event: NSEvent) {
        guard let copy = CGEvent(keyboardEventSource: nil, virtualKey: event.keyCode, keyDown: event.type == .keyDown) else { return }
        copy.flags = event.cgEvent?.flags ?? []
        kept.append((event.timestamp, copy))
    }

    func deliver() { deliver(until: ProcessInfo.processInfo.systemUptime + Self.longest) }

    private func deliver(until limit: TimeInterval) {
        while NSApp.keyWindow == nil, let late = NSApp.nextEvent(matching: [.keyDown, .keyUp], until: nil, inMode: .default, dequeue: true) { keep(late) }
        guard !kept.isEmpty else { return listen(false) }
        for (_, event) in kept.sorted(by: { $0.time < $1.time }) {
            event.setIntegerValueField(.eventSourceUserData, value: Self.mark)
            event.post(tap: .cgSessionEventTap)
        }
        kept = []
        guard isHolding, ProcessInfo.processInfo.systemUptime < limit else { return listen(false) }
        round += 1
        let current = round
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.quiet) { [weak self] in
            guard let self, isHolding, round == current else { return }
            deliver(until: limit)
        }
    }

    func drop() {
        listen(false)
        kept = []
    }

    private func listen(_ on: Bool) {
        isHolding = on
        if let tap { CGEvent.tapEnable(tap: tap, enable: on) }
    }

    private func hold(_ event: CGEvent) -> Bool {
        guard isHolding, [.keyDown, .keyUp].contains(event.type),
              event.getIntegerValueField(.eventSourceUserData) != Self.mark, let copy = event.copy() else { return false }
        kept.append((ProcessInfo.processInfo.systemUptime, copy))
        return true
    }
}
