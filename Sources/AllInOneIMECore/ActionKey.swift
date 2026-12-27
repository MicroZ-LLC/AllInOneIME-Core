import Foundation

public enum ActionKey: Hashable, Sendable, CaseIterable {
    case enter
    case optionTap
    case optionSpace
    case space
    case shortcut(KeyShortcut)

    public static var allCases: [ActionKey] { [.enter, .optionTap, .optionSpace, .space] }

    public static func recorded(keyCode: UInt16, usage: UInt16? = nil, modifiers: KeyModifiers, name: String) -> ActionKey? {
        recorded(KeyShortcut(keyCode: keyCode, usage: usage, modifiers: modifiers, name: name), key: MacKeyCodes.key(keyCode))
    }

    public static func recorded(
        key: Key, usage: UInt16, modifiers: Modifiers, name: String,
        roles: ModifierRoles = .mac
    ) -> ActionKey? {
        recorded(KeyShortcut(usage: usage, modifiers: roles.swappingPrimary(modifiers), name: name), key: key)
    }

    private static func recorded(_ shortcut: KeyShortcut, key: Key) -> ActionKey? {
        let modifiers = shortcut.modifiers.intersection(KeyShortcut.kinds)
        switch (key, modifiers) {
        case (.enter, []), (.keypadEnter, []): return .enter
        case (.space, []): return .space
        case (.space, [.option]): return .optionSpace
        case (.escape, _): return nil
        default: break
        }
        guard shortcut.usage != 0 else { return nil }
        if !typesNothing(key), modifiers.isDisjoint(with: [.control, .option, .command]) { return nil }
        var recorded = shortcut
        recorded.modifiers = modifiers
        return .shortcut(recorded)
    }

    static func typesNothing(_ key: Key) -> Bool {
        switch key {
        case .enter, .keypadEnter, .tab, .backspace, .forwardDelete, .f, .arrow, .home, .end, .pageUp, .pageDown: return true
        default: return false
        }
    }

    public var displayName: String {
        switch self {
        case .enter: return "⏎"
        case .optionSpace: return "⌥空格"
        case .optionTap: return "单按 ⌥"
        case .space: return "空格"
        case let .shortcut(key): return key.name
        }
    }

    public func howToPress() -> String {
        switch self {
        case .enter: return "按 ⏎"
        case .optionSpace: return "按 ⌥空格"
        case .optionTap: return "单按 ⌥"
        case .space: return "按空格"
        case let .shortcut(key): return "按 " + key.name
        }
    }
}

public struct KeyShortcut: Hashable, Codable, Sendable {
    public var keyCode: UInt16
    public var usage: UInt16
    public var modifiers: KeyModifiers
    public var name: String

    public init(keyCode: UInt16, usage: UInt16? = nil, modifiers: KeyModifiers, name: String) {
        self.keyCode = keyCode
        self.usage = usage ?? MacKeyCodes.usage(keyCode)
        self.modifiers = modifiers
        self.name = name
    }

    public init(usage: UInt16, modifiers: KeyModifiers, name: String) {
        keyCode = MacKeyCodes.code(usage: usage) ?? KeyEvent.noKeyCode
        self.usage = usage
        self.modifiers = modifiers
        self.name = name
    }

    static let kinds: Modifiers = [.shift, .control, .option, .command]

    private enum CodingKeys: String, CodingKey { case keyCode, usage, modifiers, name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let modifiers = KeyModifiers(rawValue: try c.decode(UInt16.self, forKey: .modifiers)).intersection(Self.kinds)
        let name = try c.decode(String.self, forKey: .name)
        switch (try c.decodeIfPresent(UInt16.self, forKey: .keyCode), try c.decodeIfPresent(UInt16.self, forKey: .usage)) {
        case let (keyCode?, usage?):
            self.init(keyCode: keyCode, modifiers: modifiers, name: name)
            self.usage = usage
        case let (keyCode?, nil): self.init(keyCode: keyCode, modifiers: modifiers, name: name)
        case let (nil, usage?): self.init(usage: usage, modifiers: modifiers, name: name)
        case (nil, nil):
            throw DecodingError.keyNotFound(
                CodingKeys.keyCode, .init(codingPath: c.codingPath, debugDescription: "neither keyCode nor usage"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(keyCode, forKey: .keyCode)
        try c.encode(usage, forKey: .usage)
        try c.encode(modifiers.intersection(Self.kinds).rawValue, forKey: .modifiers)
        try c.encode(name, forKey: .name)
    }

    public func matches(_ event: KeyEvent, roles: ModifierRoles = .mac) -> Bool {
        let wanted = roles.swappingPrimary(modifiers.intersection(Self.kinds))
        let sameKey = usage != 0 ? event.usage == usage : keyCode != KeyEvent.noKeyCode && event.keyCode == keyCode
        return sameKey && event.modifiers.intersection(Self.kinds) == wanted
    }
}

extension ActionKey: Codable {
    var rawName: String? {
        switch self {
        case .enter: return "enter"
        case .optionTap: return "optionTap"
        case .optionSpace: return "optionSpace"
        case .space: return "space"
        case .shortcut: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let name = try? c.decode(String.self) {
            guard let key = Self.allCases.first(where: { $0.rawName == name }) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown action key \(name)")
            }
            self = key
        } else {
            self = .shortcut(try c.decode(KeyShortcut.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if case let .shortcut(key) = self { try c.encode(key) } else { try c.encode(rawName) }
    }
}
