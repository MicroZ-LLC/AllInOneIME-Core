import Foundation

extension SettingsSchema {
    mutating func chineseTyping(_ fields: inout [Field], characters chinese: ChineseCharacters) {
        let store = store
        add(
            choice(
                "pinyinScheme", UIText.pinyinSchemeLabel,
                platform == .mac ? UIText.pinyinSchemeHelp : tr("全拼（nihao）· 双拼（小鹤：nihc）", "Full pinyin (nihao) · Shuangpin (Xiaohe: nihc)"),
                value: .string(config.typedPinyin.rawValue),
                choices: PinyinScheme.allCases.map { (Choice($0.rawValue, $0.name(in: UIText.language)), $0.isPinyin ? nil : [.mac]) },
                platforms: [.mac, .windows]),
            to: &fields
        ) { value in
            store.setPinyinScheme(PinyinScheme(setting: value.string))
        }
        add(
            choice(
                "chineseCharacters", UIText.chineseCharactersLabel, UIText.chineseCharactersHelp,
                value: .string(chinese.rawValue),
                choices: ChineseCharacters.allCases.map { (Choice($0.rawValue, $0.name(in: UIText.language)), nil) }),
            to: &fields
        ) { value in
            store.setChineseCharacters(value.string.flatMap(ChineseCharacters.init(rawValue:)) ?? store.config.typedChinese)
        }
        if config.typedPinyin.isPinyin {
            add(
                choice(
                    "shapeCode", UIText.shapeCodeLabel, UIText.shapeCodeHelp, value: .string(config.typedShapeCode?.rawValue ?? "off"),
                    choices: [(Choice("off", UIText.shapeCodeOff), nil)]
                        + ShapeCode.allCases.map { (Choice($0.rawValue, $0.name(in: UIText.language)), nil) }, platforms: [.mac]),
                to: &fields
            ) { value in
                store.config.shapeCode = ShapeCode(setting: value.string)?.rawValue
            }
        }
        var fuzzy = Field(
            id: "fuzzyPinyin", kind: .choices, label: tr("模糊音", "Fuzzy pinyin"),
            help: tr(
                "分不清的音两种拼法都能打出来，比如 zh 和 z：打 zi 也有「之」", "Sounds you don't tell apart typed either way, e.g. zh and z: zi also offers 之"),
            value: .array(config.fuzzyPinyin.map(JSON.string)))
        fuzzy.choices = FuzzyPinyin.pairs.map { Choice($0.id, $0.label) }
        add(fuzzy, to: &fields) { store.setFuzzyPinyin(Self.strings($0)) }
        removedCandidates(&fields)
    }
}
