import AppKit
import Carbon.HIToolbox
import ServiceManagement

struct Shortcut: Codable, Equatable {
    let keyCode: Int
    let modifiers: UInt
    let key: String

    static let pin = Shortcut(keyCode: kVK_ANSI_T, flags: [.control, .option], key: "T")
    static let pick = Shortcut(keyCode: kVK_ANSI_P, flags: [.control, .option], key: "P")

    static let hide = Shortcut(keyCode: kVK_ANSI_H, flags: [.control, .option], key: "H")

    init(keyCode: Int, flags: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        modifiers = flags.intersection([.control, .option, .shift, .command]).rawValue
        self.key = key
    }

    init?(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        guard !flags.isDisjoint(with: [.control, .option, .command]),
              let key = Self.name(of: event) else { return nil }
        self.init(keyCode: Int(event.keyCode), flags: flags, key: key)
    }

    var label: String {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + key
    }

    var carbonModifiers: Int {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        let values: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return values.filter { flags.contains($0.0) }.reduce(0) { $0 | $1.1 }
    }

    func matches(_ other: Shortcut) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    private static func name(of event: NSEvent) -> String? {
        let special = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                       kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        if let name = special[Int(event.keyCode)] { return name }
        guard let character = event.charactersIgnoringModifiers?.uppercased(), let scalar = character.unicodeScalars.first,
              scalar.value > 32, !(0xF700...0xF8FF).contains(scalar.value) else { return nil }
        return character
    }
}

enum Settings {
    static var pinShortcut: Shortcut {
        get { read("pinShortcut") ?? .pin }
        set { write(newValue, "pinShortcut") }
    }

    static var pickShortcut: Shortcut {
        get { read("pickShortcut") ?? .pick }
        set { write(newValue, "pickShortcut") }
    }

    static var hideShortcut: Shortcut {
        get { read("hideShortcut") ?? .hide }
        set { write(newValue, "hideShortcut") }
    }

    static var shortcuts: [Shortcut] {
        get { [pinShortcut, pickShortcut, hideShortcut] }
        set { (pinShortcut, pickShortcut, hideShortcut) = (newValue[0], newValue[1], newValue[2]) }
    }

    #if TESTING
    static let floatFrameKey = "floatFrameInTests"
    #else
    static let floatFrameKey = "floatFrame"
    #endif

    static var floatFrame: CGRect? {
        get { UserDefaults.standard.string(forKey: floatFrameKey).map(NSRectFromString) }
        set { UserDefaults.standard.set(newValue.map(NSStringFromRect), forKey: floatFrameKey) }
    }

    static let languages = ["zh-Hant": "繁體中文", "zh-Hans": "简体中文", "en": "English"]

    static var language: String? {
        get { UserDefaults.standard.string(forKey: "language") }
        set { UserDefaults.standard.set(newValue, forKey: "language") }
    }

    static var screenConfirmed: Bool {
        get { confirmedPaths.contains(Bundle.main.bundlePath) }
        set {
            let others = confirmedPaths.filter { $0 != Bundle.main.bundlePath }
            UserDefaults.standard.set(newValue ? others + [Bundle.main.bundlePath] : others, forKey: "screenConfirmedPaths")
        }
    }

    private static var confirmedPaths: [String] {
        UserDefaults.standard.stringArray(forKey: "screenConfirmedPaths") ?? []
    }

    static var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    static func setOpensAtLogin(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    private static func read(_ key: String) -> Shortcut? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }

    private static func write(_ shortcut: Shortcut, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(shortcut), forKey: key)
    }
}
