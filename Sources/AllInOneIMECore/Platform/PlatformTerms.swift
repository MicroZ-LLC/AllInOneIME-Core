import Foundation

public struct PlatformTerms: Hashable, Sendable {
    public enum KeyStyle: Hashable, Sendable { case symbols, names }

    public enum Device: Hashable, Sendable { case mac, pc }

    public enum Terminal: Hashable, Sendable { case terminalApp, window }

    public var keyStyle: KeyStyle
    public var roles: ModifierRoles
    public var device: Device
    public var terminal: Terminal
    public var appExtensions: [String]

    public init(keyStyle: KeyStyle, roles: ModifierRoles, device: Device, terminal: Terminal, appExtensions: [String]) {
        self.keyStyle = keyStyle
        self.roles = roles
        self.device = device
        self.terminal = terminal
        self.appExtensions = appExtensions
    }

    public static let mac = PlatformTerms(
        keyStyle: .symbols, roles: .mac, device: .mac, terminal: .terminalApp,
        appExtensions: ["app"])
    public static let windows = PlatformTerms(
        keyStyle: .names, roles: .windows, device: .pc, terminal: .window,
        appExtensions: ["lnk", "exe"])

    public func name(_ modifier: Key.ModifierKind) -> String {
        switch (keyStyle, modifier) {
        case (.symbols, .command): return "⌘"
        case (.symbols, .control): return "⌃"
        case (.symbols, .option): return "⌥"
        case (.symbols, .shift): return "⇧"
        case (.names, .command): return "Win"
        case (.names, .control): return "Ctrl"
        case (.names, .option): return "Alt"
        case (.names, .shift): return "Shift"
        }
    }

    public func shortcut(_ modifier: Key.ModifierKind, _ key: String) -> String {
        name(modifier) + (keyStyle == .names ? "+" : "") + key
    }

    public func command(_ key: String) -> String { shortcut(roles.primary, key) }

    public var systemName: String { device == .mac ? "macOS" : "Windows" }

    var computer: String { device == .mac ? "Mac" : "Windows PC" }

    var longestLink: Int { device == .mac ? ChatHandoff.maxURLLength : 2081 }

    public var copy: String { command("C") }

    public var paste: String { shortcut(roles.pasteAnywhere ?? roles.primary, "V") }

    public var again: String { command("R") }

    public var enter: String { keyStyle == .symbols ? "⏎" : "Enter" }

    public var shiftEnter: String { shortcut(.shift, enter) }

    public var backspace: String { keyStyle == .symbols ? "⌫" : "Backspace" }

    public func name(_ shortcut: KeyShortcut, space: String = "Space") -> String {
        guard keyStyle == .names else { return shortcut.name }
        let held = roles.swappingPrimary(shortcut.modifiers)
        let modifiers = [Key.ModifierKind.command, .control, .option, .shift].filter { held.contains(.kind($0)) }
        return (modifiers.map(name) + [key(of: shortcut, space: space)]).joined(separator: "+")
    }

    func key(of shortcut: KeyShortcut, space: String) -> String {
        let code = shortcut.usage != 0 ? MacKeyCodes.code(usage: shortcut.usage) : shortcut.keyCode
        switch code.map(MacKeyCodes.key) ?? .other {
        case .enter, .keypadEnter: return enter
        case .backspace: return backspace
        case .forwardDelete: return "Delete"
        case .tab: return "Tab"
        case .space: return space
        case .escape: return "Esc"
        case .arrow(.left): return "←"
        case .arrow(.right): return "→"
        case .arrow(.up): return "↑"
        case .arrow(.down): return "↓"
        case .home: return "Home"
        case .end: return "End"
        case .pageUp: return "Page Up"
        case .pageDown: return "Page Down"
        case .insert: return "Insert"
        case let .f(number): return "F\(number)"
        default:
            var rest = Substring(shortcut.name)
            while let first = rest.first, "⌃⌥⇧⌘".contains(first), rest.count > 1 { rest = rest.dropFirst() }
            while let plus = rest.dropLast().firstIndex(of: "+"), ["Win", "Ctrl", "Alt", "Shift"].contains(String(rest[..<plus])) {
                rest = rest[rest.index(after: plus)...]
            }
            return String(rest)
        }
    }

    public func pick(_ number: Int) -> String { shortcut(roles.pick, String(number)) }

    public func picks(_ count: Int) -> String {
        guard count > 1 else { return pick(1) }
        return pick(1) + "–" + (keyStyle == .symbols ? pick(count) : String(count))
    }

    public var voiceKey: String {
        guard case let .modifier(kind, _) = roles.voiceHold else { return "fn" }
        return name(kind)
    }

    public var voiceKeyHasSide: Bool { roles.voiceHold.modifierKind != nil }

    public var actionTap: String { name(roles.actionTap) }

    public func isApp(_ path: String) -> Bool {
        let name = path.lowercased()
        return appExtensions.contains { name.hasSuffix("." + $0) }
    }
}
