import Foundation

public enum MagicChord {
    public static let recommended = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    public static func recorded(keyCode: UInt16, usage: UInt16, modifiers: Modifiers, characters: String) -> KeyShortcut {
        let kinds = modifiers.intersection(KeyShortcut.kinds)
        let key = MacKeyCodes.key(MacKeyCodes.code(usage: usage) ?? keyCode)
        let label = namedLabel(key, language: "en", spoken: true) ?? printable(characters)?.uppercased() ?? usLabel(usage) ?? ""
        return KeyShortcut(keyCode: keyCode, usage: usage, modifiers: kinds, name: symbols(kinds) + label)
    }

    public static func problem(_ chord: KeyShortcut, actionKey: ActionKey?, roles: ModifierRoles = .mac) -> MagicChordProblem? {
        let kinds = chord.modifiers.intersection(KeyShortcut.kinds)
        let key = key(of: chord)
        let missing = chord.usage == 0 || !hasKey(chord.usage)
        if missing || [.capsLock, .function, .other].contains(key) || key.modifierKind != nil { return .notAKey }
        if key == .escape { return .escape }
        if kinds.isEmpty { return .noModifier }
        if kinds.rawValue.nonzeroBitCount > 1 { return .twoModifiers }
        if kinds == .command, key == .tab { return .switchesApps }
        if edits(key) { return .editingKey }
        if kinds == .shift, key == .character || key == .space { return .shiftTypes }
        if kinds == roles.pasteAnywhere.map(Modifiers.kind), chord.usage == 0x19 { return .pasteAnywhere }
        if kinds == .option, key == .character { return .optionTypes }
        if takenByPanels(chord, kinds: kinds, roles: roles) { return .panelKey }
        if kinds == Modifiers.kind(roles.primary), key == .character, chord.usage != 0x35 { return .menuShortcut }
        if kinds == .control, Self.letterUsages.contains(chord.usage) { return .editingKey }
        return isActionKey(chord, actionKey) ? .actionKey : nil
    }

    public static func keys(_ chord: KeyShortcut, language: String, terms: PlatformTerms = Platform.current.terms) -> [String] {
        parts(chord, language: language, spoken: false, terms: terms)
    }

    public static func name(_ chord: KeyShortcut, language: String, terms: PlatformTerms = Platform.current.terms) -> String {
        keys(chord, language: language, terms: terms).joined()
    }

    public static func spokenName(_ chord: KeyShortcut, language: String, terms: PlatformTerms = Platform.current.terms) -> String {
        parts(chord, language: language, spoken: true, terms: terms).joined()
    }

    public static func isRecommended(_ chord: KeyShortcut?) -> Bool {
        guard let chord else { return false }
        return chord.usage == recommended.usage && chord.modifiers.intersection(KeyShortcut.kinds) == .option
    }

    public static func suggestion(actionKey: ActionKey?, takers: [MagicChordTaker], current: KeyShortcut?, shown: KeyShortcut?)
        -> KeyShortcut?
    {
        guard !isRecommended(current), !isRecommended(shown) else { return nil }
        return check(recommended, actionKey: actionKey, takers: takers) == .free ? recommended : nil
    }

    public static func check(_ chord: KeyShortcut, actionKey: ActionKey?, takers: [MagicChordTaker]) -> MagicChordCheck {
        if let problem = problem(chord, actionKey: actionKey) { return .refused(problem) }
        return takers.isEmpty ? .free : .taken(takers)
    }

    private static func parts(_ chord: KeyShortcut, language: String, spoken: Bool, terms: PlatformTerms) -> [String] {
        guard terms.keyStyle == .symbols else {
            let kinds = terms.roles.swappingPrimary(chord.modifiers.intersection(KeyShortcut.kinds))
            let held = [Key.ModifierKind.control, .option, .shift, .command].filter { kinds.contains(Modifiers.kind($0)) }
            let named =
                key(of: chord) == .character
                ? label(chord, language: language, spoken: true)
                : terms.key(of: chord, space: InterfaceWords(language: language).tr("空格", "Space"))
            return held.map { terms.name($0) + "+" } + [named]
        }
        let symbols = symbols(chord.modifiers.intersection(KeyShortcut.kinds))
        return [symbols, label(chord, language: language, spoken: spoken)].filter { !$0.isEmpty }
    }

    static func label(_ chord: KeyShortcut, language: String, spoken: Bool) -> String {
        let key = key(of: chord)
        if let named = namedLabel(key, language: language, spoken: spoken) { return named }
        let symbols = symbols(chord.modifiers.intersection(KeyShortcut.kinds))
        let written = chord.name.hasPrefix(symbols) ? String(chord.name.dropFirst(symbols.count)) : chord.name
        return key == .character ? printable(written) ?? usLabel(chord.usage) ?? "" : written
    }

    static func symbols(_ modifiers: Modifiers) -> String {
        [(Modifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .filter { modifiers.contains($0.0) }.map(\.1).joined()
    }

    private static func key(of chord: KeyShortcut) -> Key {
        MacKeyCodes.key(MacKeyCodes.code(usage: chord.usage) ?? chord.keyCode)
    }

    private static func hasKey(_ usage: UInt16) -> Bool {
        MacKeyCodes.code(usage: usage) != nil || WindowsKeyCodes.usageByScanCode.values.contains(usage)
    }

    private static func edits(_ key: Key) -> Bool {
        switch key {
        case .enter, .keypadEnter, .tab, .backspace, .forwardDelete, .arrow, .home, .end, .pageUp, .pageDown, .insert: return true
        default: return false
        }
    }

    private static func takenByPanels(_ chord: KeyShortcut, kinds: Modifiers, roles: ModifierRoles) -> Bool {
        kinds == Modifiers.kind(roles.primary) && chord.usage == 0x15
    }

    static let letterUsages: ClosedRange<UInt16> = 0x04...0x1D

    private static func isActionKey(_ chord: KeyShortcut, _ actionKey: ActionKey?) -> Bool {
        let kinds = chord.modifiers.intersection(KeyShortcut.kinds)
        switch actionKey {
        case .optionSpace?: return chord.usage == 0x2C && kinds == .option
        case let .shortcut(shortcut)?: return shortcut.usage == chord.usage && shortcut.modifiers.intersection(KeyShortcut.kinds) == kinds
        default: return false
        }
    }

    private static func namedLabel(_ key: Key, language: String, spoken: Bool) -> String? {
        switch key {
        case .space: return spoken ? InterfaceWords(language: language).tr("空格", "Space") : "␣"
        case let .f(number): return "F\(number)"
        case .enter: return "⏎"
        case .keypadEnter: return "⌤"
        case .tab: return "⇥"
        case .backspace: return "⌫"
        case .forwardDelete: return "⌦"
        case .escape: return "⎋"
        case let .arrow(arrow): return arrows[arrow]
        case .home: return "↖"
        case .end: return "↘"
        case .pageUp: return "⇞"
        case .pageDown: return "⇟"
        default: return nil
        }
    }

    private static let arrows: [Key.Arrow: String] = [.left: "←", .right: "→", .up: "↑", .down: "↓"]

    private static func printable(_ text: String) -> String? {
        guard let first = text.unicodeScalars.first, text.count == 1,
            !CharacterSet.controlCharacters.union(.whitespacesAndNewlines).contains(first), first.value != 0xA0
        else { return nil }
        return text
    }

    private static let usLabels: [UInt16: String] = {
        var labels: [UInt16: String] = [:]
        for (offset, letter) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() { labels[0x04 + UInt16(offset)] = String(letter) }
        for (offset, digit) in "1234567890".enumerated() { labels[0x1E + UInt16(offset)] = String(digit) }
        for (offset, digit) in "1234567890".enumerated() { labels[0x59 + UInt16(offset)] = String(digit) }
        let symbols: [UInt16: String] = [
            0x2D: "-", 0x2E: "=", 0x2F: "[", 0x30: "]", 0x31: "\\", 0x33: ";", 0x34: "'", 0x35: "`", 0x36: ",", 0x37: ".",
            0x38: "/", 0x54: "/", 0x55: "*", 0x56: "-", 0x57: "+", 0x63: ".", 0x67: "=",
        ]
        return labels.merging(symbols) { $1 }
    }()

    private static func usLabel(_ usage: UInt16) -> String? { usLabels[usage] }
}
