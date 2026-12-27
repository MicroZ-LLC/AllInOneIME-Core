import Foundation

extension PanelPresenter {
    struct AIRows {
        var original: String?
        var targets: [String]
        var places: [[Int]] = []

        func label(round: Int, version shown: Int, of text: String) -> String {
            let own = AICommand.labelled(text).label
            guard round == 0, !targets.isEmpty else { return own }
            let version = places.first.flatMap { $0.indices.contains(shown) ? $0[shown] : nil } ?? shown
            if targets.count > 1 { return targets.indices.contains(version) ? targets[version] : own }
            return own.isEmpty && version < 3 ? targets[0] : own
        }
    }

    func aiRows(_ composer: Composer) -> AIRows {
        AIRows(
            original: composer.refinements.isEmpty ? composer.originalText : nil,
            targets: aiTargets(composer).map { t.name($0, typing: config.typedChinese) }, places: composer.chatVersionPlaces)
    }

    func aiTargets(_ composer: Composer) -> [OutputLanguage] {
        guard let command = composer.activeCommand, let preset = command.preset else { return [] }
        var (mode, text) = WritingMode.parse(
            command, composer.sentText, trigger: config.triggerWhileOn,
            offered: Command.preset(preset.other, in: composer.commands)?.name)
        if mode == .improve, config.improveTranslates { mode = .both }
        guard mode != .improve else { return [] }
        return AICommand.targets(mode, text: composer.askedSelectionInUse ?? text, config: config)
    }

    func aiChatTitle(_ composer: Composer) -> String {
        guard let command = composer.activeCommand else { return "" }
        let name = config.commandPrefix + command.name
        guard composer.chatRound == 1 else { return name + " · " + roundName(composer.chatRound) }
        let targets = aiTargets(composer).map { t.name($0, typing: config.typedChinese) }
        let what: String?
        switch command.preset {
        case .improve? where targets.isEmpty: what = command.presetSummary ?? t.tr("润色", "Polish")
        case .some:
            what = targets.isEmpty ? nil : t.tr("翻译成\(targets.joined(separator: "、"))", "Translate into \(targets.joined(separator: ", "))")
        case nil: what = command.custom?.summary
        }
        return what.flatMap { $0.isEmpty ? nil : name + " · " + $0 } ?? name
    }

    func aiLoading(_ composer: Composer) -> String {
        guard composer.activeCommand?.preset != nil, composer.chatRound == 1 else { return t.tr("AI 回答中…", "Answering…") }
        return aiTargets(composer).isEmpty ? t.tr("AI 润色中…", "Polishing…") : t.tr("AI 翻译中…", "Translating…")
    }

    func aiSaid(_ versions: Int) -> String {
        versions == 1 ? t.tr("给了 1 种说法", "Gave 1 version") : t.tr("给了 \(versions) 种说法", "Gave \(versions) versions")
    }

    func aiPickDigits(_ picks: [Composer.Choice]) -> String {
        let digits = picks.compactMap { Int($0.label) }.filter { $0 <= 9 }
        guard let low = digits.min(), let high = digits.max() else { return "1" }
        return low == high ? String(low) : "\(low)–\(high)"
    }
}
