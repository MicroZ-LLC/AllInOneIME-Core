import Foundation

extension SettingsSchema {
    static let magicChordField = "magicChord"
    private static let offeredChords = [
        KeyShortcut(usage: 0x35, modifiers: .command, name: "⌘`"),
        MagicChord.recommended,
    ]

    private static func chordID(_ chord: KeyShortcut) -> String {
        "\(chord.modifiers.intersection(KeyShortcut.kinds).rawValue):\(chord.usage)"
    }

    mutating func actionKeyField(_ fields: inout [Field]) {
        let (store, terms) = (store, terms)
        var keys: [(Choice, [SettingsPlatform]?)] = [
            (Choice("enter", UIText.pickerName(.enter, terms: terms)), nil),
            (Choice("optionTap", UIText.pickerName(.optionTap, terms: terms)), nil),
            (Choice("optionSpace", UIText.pickerName(.optionSpace, terms: terms)), nil),
            (Choice("space", UIText.pickerName(.space, terms: terms)), nil),
        ]
        let actionKey = config.actionKey.rawName ?? "shortcut"
        if case .shortcut = config.actionKey {
            keys.append((Choice("shortcut", UIText.pickerName(config.actionKey, terms: terms)), nil))
        }
        var field = choice(
            "actionKey", tr("执行键", "Action key"), UIText.actionKeyNote(config.actionKey, terms: terms, chord: config.magicChord),
            value: .string(actionKey), choices: keys)
        if platform == .windows { field.records = true }
        add(field, to: &fields) { value in
            if let pressed = value.string.flatMap(PressedKey.init) {
                store.config.actionKey = try pressed.actionKey("actionKey", terms: terms)
            } else if let key = value.string.flatMap(ActionKey.named) {
                store.config.actionKey = key
            }
        }
    }

    mutating func magicKeyFields(_ fields: inout [Field]) {
        let store = store
        add(
            text(
                "commandTrigger", tr("魔法键", "Magic key"),
                MagicKeyText.symbolHelp(chord: config.magicChord, language: UIText.language, terms: terms),
                value: config.triggerWhileOn ?? "", placeholder: "@"), to: &fields
        ) { value in
            guard let trigger = value.string else {
                throw SettingsProblem(.badValue, field: "commandTrigger", message: SettingsService.badValue)
            }
            if let problem = Config.commandTriggerProblem(trigger) {
                throw SettingsProblem(.badValue, field: "commandTrigger", message: problem.errorDescription ?? SettingsService.badValue)
            }
            store.config.chooseCommandTrigger(trigger)
        }
        magicChordFields(&fields)
    }

    private mutating func magicChordFields(_ fields: inout [Field]) {
        let (store, terms, off) = (store, terms, "off")
        var chords = Self.offeredChords
        if let current = config.magicChord, !chords.contains(where: { Self.chordID($0) == Self.chordID(current) }) {
            chords.append(current)
        }
        let choices =
            [(Choice(off, tr("不用", "None")), [SettingsPlatform]?.none)]
            + chords.map { (Choice(Self.chordID($0), MagicChord.spokenName($0, language: UIText.language, terms: terms)), nil) }
        var field = choice(
            Self.magicChordField, tr("组合键", "Key combination"),
            tr("在任何位置按下就打开命令列表，不用先到行首。", "Opens the commands anywhere, not only at the start of a line."),
            value: .string(config.magicChord.map(Self.chordID) ?? off), choices: choices, platforms: [.windows])
        field.records = true
        add(field, to: &fields) { value in
            let actionKey = store.config.actionKey
            let chord =
                try value.string.flatMap(PressedKey.init)?.magicChord(Self.magicChordField, terms: terms)
                ?? chords.first { Self.chordID($0) == value.string }
            if let chord, let problem = MagicChord.problem(chord, actionKey: actionKey.asShortcut(terms.roles)) {
                throw SettingsProblem(
                    .badValue, field: Self.magicChordField, message: problem.message(chord, language: UIText.language, terms: terms))
            }
            store.config.magicChord = chord
        }
    }
}
