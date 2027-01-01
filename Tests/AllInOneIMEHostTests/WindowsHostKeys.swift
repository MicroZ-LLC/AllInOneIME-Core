import AllInOneIMECore
import AllInOneIMEWire

enum WindowsHostKeys {
    private static let letters: [UInt16] = [
        0x1E, 0x30, 0x2E, 0x20, 0x12, 0x21, 0x22, 0x23, 0x17, 0x24, 0x25, 0x26, 0x32, 0x31, 0x18, 0x19, 0x10, 0x13, 0x1F, 0x14, 0x16,
        0x2F, 0x11, 0x2D, 0x15, 0x2C,
    ]
    private static let digits = Array(")!@#$%^&*(")
    private static let marks: [(plain: Character, shifted: Character, vk: UInt16, scan: UInt16)] = [
        (",", "<", 0xBC, 0x33), (".", ">", 0xBE, 0x34), ("/", "?", 0xBF, 0x35), (";", ":", 0xBA, 0x27), ("'", "\"", 0xDE, 0x28),
        ("-", "_", 0xBD, 0x0C), ("=", "+", 0xBB, 0x0D), ("[", "{", 0xDB, 0x1A), ("]", "}", 0xDD, 0x1B), ("\\", "|", 0xDC, 0x2B),
        ("`", "~", 0xC0, 0x29),
    ]

    static func text(of key: NamedKey, shift: Bool) -> String {
        switch key {
        case let .character(character): shift ? character.uppercased() : String(character)
        case .space: " "
        default: ""
        }
    }

    static func modifier(_ kind: Key.ModifierKind, held: Set<Key.ModifierKind>) -> WireKey {
        let (vk, scan): (UInt16, UInt16) = switch kind {
        case .shift: (0x10, 0x2A)
        case .control: (0x11, 0x1D)
        case .option: (0x12, 0x38)
        case .command: (0x5B, 0x5B)
        }
        return WireKey(vk: vk, scan: scan, extended: kind == .command, modifiers: modifiers(held))
    }

    static func key(_ key: NamedKey, typing text: String, held: Set<Key.ModifierKind>) -> (WireKey, shifted: Bool)? {
        guard let (vk, scan, shift, extended) = place(of: key, typing: text) else { return nil }
        let shifted = shift && !held.contains(.shift)
        let types = held.isDisjoint(with: [.control, .option, .command])
        return (WireKey(vk: vk, scan: scan, extended: extended, text: types ? text : "", textIgnoringModifiers: text,
                        modifiers: modifiers(shifted ? held.union([.shift]) : held)), shifted)
    }

    private static func modifiers(_ held: Set<Key.ModifierKind>) -> Modifiers {
        held.reduce(into: Modifiers()) { $0.formUnion([.kind($1), .side(.left, of: $1)]) }
    }

    private static func place(of key: NamedKey, typing text: String) -> (vk: UInt16, scan: UInt16, shift: Bool, extended: Bool)? {
        switch key {
        case .character: text.first.flatMap(place).map { ($0.vk, $0.scan, $0.shift, false) }
        case .space: (0x20, 0x39, false, false)
        case .enter: (0x0D, 0x1C, false, false)
        case .escape: (0x1B, 0x01, false, false)
        case .tab: (0x09, 0x0F, false, false)
        case .backspace: (0x08, 0x0E, false, false)
        case .forwardDelete: (0x2E, 0x53, false, true)
        case .left: (0x25, 0x4B, false, true)
        case .up: (0x26, 0x48, false, true)
        case .right: (0x27, 0x4D, false, true)
        case .down: (0x28, 0x50, false, true)
        case .home: (0x24, 0x47, false, true)
        case .end: (0x23, 0x4F, false, true)
        case .pageUp: (0x21, 0x49, false, true)
        case .pageDown: (0x22, 0x51, false, true)
        case .function: nil
        }
    }

    private static func place(of character: Character) -> (vk: UInt16, scan: UInt16, shift: Bool)? {
        if character == " " { return (0x20, 0x39, false) }
        if character.isASCII, character.isLetter, let ascii = character.uppercased().first?.asciiValue {
            return (UInt16(ascii), letters[Int(ascii) - 0x41], character.isUppercase)
        }
        if let digit = character.wholeNumberValue ?? digits.firstIndex(of: character) {
            return (UInt16(0x30 + digit), digit == 0 ? 0x0B : UInt16(digit + 1), !character.isNumber)
        }
        guard let mark = marks.first(where: { $0.plain == character || $0.shifted == character }) else { return nil }
        return (mark.vk, mark.scan, mark.shifted == character)
    }
}
