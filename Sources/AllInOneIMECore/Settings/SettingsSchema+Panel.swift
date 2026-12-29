import Foundation

extension SettingsSchema {
    mutating func translateAsYouType(_ fields: inout [Field]) {
        let store = store
        add(
            toggle(
                "translateAsYouType", UIText.translateAsYouTypeLabel, UIText.translateAsYouTypeHelp(terms: terms),
                config.translateAsYouType, platforms: [.mac]),
            to: &fields
        ) { store.config.translateAsYouType = Self.bool($0) }
    }

    mutating func panel(_ fields: inout [Field]) {
        let store = store
        translateAsYouType(&fields)
        add(
            choice(
                "candidateLayout", tr("候选排列", "Candidate layout"),
                config.candidateLayout == .horizontal
                    ? tr(
                        "候选并排，像系统自带的输入法：← → 选词（拼音里先把光标移到末尾），↓ 展开五行，- = 翻页。",
                        "Candidates side by side, like the system's own: ← → choose (in pinyin, once the caret is at the end), ↓ opens five rows, - = turn the page."
                    )
                    : tr(
                        "选词（拼音、印地语）的候选一个一个往下排：↑↓ 选词，← → 或 - = 翻页。",
                        "Word candidates (pinyin, Hindi) one under the other: ↑↓ choose, ← → or - = turn the page."),
                value: .string(config.candidateLayout.rawValue),
                choices: [(Choice("vertical", tr("竖排", "Vertical")), nil), (Choice("horizontal", tr("横排", "Horizontal")), nil)]),
            to: &fields
        ) { value in
            store.config.candidateLayout = value.string.flatMap(CandidateArrangement.init(rawValue:)) ?? store.config.candidateLayout
        }
        add(
            toggle("keyHints", tr("显示按键提示", "Show key hints"), UIText.keyHintsHelp(terms: terms), config.keyHints),
            to: &fields
        ) { store.config.keyHints = Self.bool($0) }
    }
}
