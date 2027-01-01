import Foundation

struct PressedKey {
    static let prefix = "press:"

    let usage: UInt16
    let modifiers: Modifiers
    let characters: String

    init?(_ value: String) {
        guard value.hasPrefix(Self.prefix) else { return nil }
        let parts = value.dropFirst(Self.prefix.count).split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let modifiers = UInt16(parts[0]), let usage = UInt16(parts[1]), usage != 0, parts[2].count <= 2 else {
            return nil
        }
        self.usage = usage
        self.modifiers = Modifiers(rawValue: modifiers).intersection(KeyShortcut.kinds)
        characters = String(parts[2])
    }

    static func takes(_ value: AIConfig.JSONValue, in field: SettingsDocument.Field) -> Bool {
        field.records == true && value.string.flatMap(PressedKey.init) != nil
    }

    private var code: UInt16? { MacKeyCodes.code(usage: usage) }

    private func shortcut(_ roles: ModifierRoles) -> KeyShortcut {
        MagicChord.recorded(
            keyCode: code ?? KeyEvent.noKeyCode, usage: usage, modifiers: roles.swappingPrimary(modifiers), characters: characters)
    }

    private func unseen(_ terms: PlatformTerms) -> String? {
        guard terms.keyStyle == .names else { return nil }
        let isAltSpace = modifiers == .option && usage == MagicChord.recommended.usage
        guard modifiers.contains(.command) || modifiers.contains(.option) && !isAltSpace else { return nil }
        let name = terms.name(shortcut(terms.roles), space: tr("空格", "Space"))
        return tr("\(name) 到不了输入法，换一个组合键。", "\(name) doesn't reach an input method. Use another combination.")
    }

    private func problem(_ field: String, _ message: String) -> SettingsProblem {
        SettingsProblem(.badValue, field: field, message: message)
    }

    func magicChord(_ field: String, terms: PlatformTerms) throws -> KeyShortcut {
        if let unseen = unseen(terms) { throw problem(field, unseen) }
        return shortcut(terms.roles)
    }

    func actionKey(_ field: String, terms: PlatformTerms) throws -> ActionKey {
        if let unseen = unseen(terms) { throw problem(field, unseen) }
        let key = code.map(MacKeyCodes.key) ?? .other
        if key == .space, !modifiers.isEmpty {
            return modifiers == Modifiers.kind(terms.roles.actionTap) ? .optionSpace : .shortcut(shortcut(terms.roles))
        }
        let name = shortcut(terms.roles).name
        guard let recorded = ActionKey.recorded(key: key, usage: usage, modifiers: modifiers, name: name, roles: terms.roles) else {
            let held = terms.name(terms.roles.primary)
            throw problem(field, tr("单个键不能用，要加 \(held)。", "A single key can't be used: add \(held)."))
        }
        return recorded
    }
}

extension ActionKey {
    func asShortcut(_ roles: ModifierRoles) -> ActionKey {
        guard self == .optionSpace, roles.actionTap != ModifierRoles.mac.actionTap else { return self }
        let held = roles.swappingPrimary(Modifiers.kind(roles.actionTap))
        return .shortcut(KeyShortcut(usage: MagicChord.recommended.usage, modifiers: held, name: ""))
    }
}

extension SettingsDocument.Field {
    func offers(_ value: AIConfig.JSONValue) -> Bool {
        choices?.contains { $0.value == value && ($0.disabled != true || value == self.value ?? .null) } == true
    }
}
