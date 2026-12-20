import Foundation

public typealias KeyModifiers = Modifiers

public struct KeyEvent: Equatable, Sendable {
    public var keyCode: UInt16 {
        didSet { (key, usage) = (MacKeyCodes.key(keyCode), MacKeyCodes.usage(keyCode)) }
    }
    public private(set) var key: Key
    public private(set) var usage: UInt16
    public var characters: String
    public var charactersIgnoringModifiers: String
    public var modifiers: KeyModifiers
    public var isRepeat: Bool
    public var isDeadKey = false
    public var composed: String?

    public init(
        keyCode: UInt16, usage: UInt16? = nil, characters: String, charactersIgnoringModifiers: String? = nil,
        modifiers: KeyModifiers = [], isRepeat: Bool = false
    ) {
        self.keyCode = keyCode
        key = MacKeyCodes.key(keyCode)
        self.usage = usage ?? MacKeyCodes.usage(keyCode)
        self.characters = characters
        self.charactersIgnoringModifiers = charactersIgnoringModifiers ?? characters
        self.modifiers = modifiers
        self.isRepeat = isRepeat
    }

    public init(
        key: Key, usage: UInt16, characters: String, charactersIgnoringModifiers: String? = nil,
        modifiers: Modifiers = [], isRepeat: Bool = false
    ) {
        keyCode = MacKeyCodes.code(usage: usage) ?? Self.noKeyCode
        self.key = key
        self.usage = usage
        self.characters = characters
        self.charactersIgnoringModifiers = charactersIgnoringModifiers ?? characters
        var modifiers = modifiers
        if modifiers.contains(.altGraph) {
            modifiers.remove(.altGraph)
            if !characters.isEmpty, characters.unicodeScalars.allSatisfy(Self.isPrintable) { modifiers.subtract([.control, .option]) }
        }
        self.modifiers = modifiers
        self.isRepeat = isRepeat
    }

    public static let noKeyCode: UInt16 = 0xFFFF

    public func replacingKey(_ key: Key) -> KeyEvent {
        var event = self
        if let entry = MacKeyCodes.entries.first(where: { $0.key == key }) {
            event.keyCode = entry.code
        } else {
            event.keyCode = Self.noKeyCode
            (event.key, event.usage) = (key, 0)
        }
        return event
    }

    public var printableText: String? {
        guard modifiers.isDisjoint(with: [.control, .command]), !characters.isEmpty,
              characters.unicodeScalars.allSatisfy(Self.isPrintable)
        else { return nil }
        return characters
    }

    static func isPrintable(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.generalCategory == .control { return false }
        if (0xF700...0xF8FF).contains(scalar.value) { return false }
        return true
    }
}

public enum VirtualKey {
    public static let returnKey: UInt16 = 0x24
    public static let keypadEnter: UInt16 = 0x4C
    public static let tab: UInt16 = 0x30
    public static let space: UInt16 = 0x31
    public static let delete: UInt16 = 0x33
    public static let escape: UInt16 = 0x35
    public static let forwardDelete: UInt16 = 0x75
    public static let home: UInt16 = 0x73
    public static let end: UInt16 = 0x77
    public static let pageUp: UInt16 = 0x74
    public static let pageDown: UInt16 = 0x79
    public static let left: UInt16 = 0x7B
    public static let right: UInt16 = 0x7C
    public static let down: UInt16 = 0x7D
    public static let up: UInt16 = 0x7E
    public static let leftShift: UInt16 = 0x38
    public static let rightShift: UInt16 = 0x3C
    public static let leftOption: UInt16 = 0x3A
    public static let rightOption: UInt16 = 0x3D
    public static let leftCommand: UInt16 = 0x37
    public static let rightCommand: UInt16 = 0x36
    public static let function: UInt16 = 0x3F
    public static let functionKeys: [UInt16] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
}

public enum RimeKey {
    public static let shiftMask: Int32 = 1 << 0
    public static let lockMask: Int32 = 1 << 1
    public static let controlMask: Int32 = 1 << 2
    public static let altMask: Int32 = 1 << 3
    public static let superMask: Int32 = 1 << 26
    public static let releaseMask: Int32 = 1 << 30

    public static let shiftL: Int32 = 0xFFE1
    public static let shiftR: Int32 = 0xFFE2
    public static let space: Int32 = 0x0020
    public static let backSpace: Int32 = 0xFF08
    public static let tab: Int32 = 0xFF09
    public static let returnKey: Int32 = 0xFF0D
    public static let escape: Int32 = 0xFF1B
    public static let home: Int32 = 0xFF50
    public static let left: Int32 = 0xFF51
    public static let up: Int32 = 0xFF52
    public static let right: Int32 = 0xFF53
    public static let down: Int32 = 0xFF54
    public static let pageUp: Int32 = 0xFF55
    public static let pageDown: Int32 = 0xFF56
    public static let end: Int32 = 0xFF57
    public static let delete: Int32 = 0xFFFF
    public static let f1: Int32 = 0xFFBE

    static func special(_ key: Key) -> Int32? {
        switch key {
        case .enter, .keypadEnter: return returnKey
        case .tab: return tab
        case .space: return space
        case .backspace: return backSpace
        case .forwardDelete: return delete
        case .escape: return escape
        case .home: return home
        case .end: return end
        case .pageUp: return pageUp
        case .pageDown: return pageDown
        case .arrow(.left): return left
        case .arrow(.right): return right
        case .arrow(.up): return up
        case .arrow(.down): return down
        case let .f(n) where (1...12).contains(n): return f1 + Int32(n - 1)
        default: return nil
        }
    }

    public static func mask(for modifiers: KeyModifiers) -> Int32 {
        var mask: Int32 = 0
        if modifiers.contains(.shift) { mask |= shiftMask }
        if modifiers.contains(.capsLock) { mask |= lockMask }
        if modifiers.contains(.control) { mask |= controlMask }
        if modifiers.contains(.option) { mask |= altMask }
        if modifiers.contains(.command) { mask |= superMask }
        return mask
    }

    public static func map(_ event: KeyEvent) -> (keycode: Int32, mask: Int32)? {
        let mask = mask(for: event.modifiers)
        if let special = special(event.key) { return (special, mask) }

        var chars = event.charactersIgnoringModifiers
        let capitalOnly = event.modifiers.isSubset(of: [.shift, .capsLock])
        if let first = chars.unicodeScalars.first {
            if capitalOnly && !first.properties.isAlphabetic {
                chars = event.characters
            } else if !capitalOnly && !first.isASCII {
                chars = event.characters
            }
        }
        guard chars.unicodeScalars.count == 1, let scalar = chars.unicodeScalars.first,
              (0x20...0x7E).contains(scalar.value)
        else { return nil }
        var value = scalar.value
        if !event.modifiers.isDisjoint(with: [.shift, .capsLock]), (0x61...0x7A).contains(value) {
            value -= 0x20
        }
        return (Int32(value), mask)
    }
}
