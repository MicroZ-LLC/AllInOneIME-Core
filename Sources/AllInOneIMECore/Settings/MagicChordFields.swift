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
        add(
            choice(
                Self.magicChordField, tr("组合键", "Key combination"),
                tr("在任何位置按下就打开命令列表，不用先到行首。", "Opens the commands anywhere, not only at the start of a line."),
                value: .string(config.magicChord.map(Self.chordID) ?? off), choices: choices, platforms: [.windows]),
            to: &fields
        ) { value in
            let chord = chords.first { Self.chordID($0) == value.string }
            if let chord, let problem = MagicChord.problem(chord, actionKey: store.config.actionKey) {
                throw SettingsProblem(
                    .badValue, field: Self.magicChordField, message: problem.message(chord, language: UIText.language, terms: terms))
            }
            store.config.magicChord = chord
        }
    }
}
