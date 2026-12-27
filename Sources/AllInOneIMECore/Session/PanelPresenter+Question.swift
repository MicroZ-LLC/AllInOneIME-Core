import Foundation

extension PanelPresenter {
    func questionPanel(_ composer: Composer, into model: inout PanelModel) {
        let asks = composer.questionAskRows, found = composer.questionMatches
        let digits = composer.questionDigitsPick, key = t.name(composer.actionKey, terms: terms), paste = terms.paste
        let recent = found.enumerated().map { index, entry in
            PanelModel.Row(
                label: digits ? String(index + 1) : "",
                text: SessionText.preview(entry.question.replacingOccurrences(of: "\n", with: " ")),
                comment: t.ago(entry.date), kind: .candidate)
        }
        if asks.isEmpty {
            model.rows = recent
            model.highlighted = composer.questionHighlight
        } else {
            model.rows = numbered(asks.map { askRow($0, composer) } + recent)
            model.highlighted = composer.questionHighlight.map { asks.count + $0 } ?? composer.questionAskHighlighted
            model.hints = [PanelModel.Hint(pickByNumber, t.tr("选", "pick", key: "oneAt.pickByPlace"))]
        }
        let repeatsRows = !asks.isEmpty && (composer.actionKey != .space || composer.spaceActs)
        model.status =
            composer.sentText.isEmpty
            ? .hint(t.tr("最近问过的：选一个看当时的答案，或者写新问题", "Recently asked: pick one to see its answer again, or write a new question"))
            : repeatsRows
                ? .none : .hint(SessionText.draftHint(composer, config: config.applying(app: app), language: language, terms: terms))
        if let hint = frontHint(composer) { model.status = .hint(hint) }
        defer { model.hints = model.withEscape(model.hints) }
        if found.isEmpty {
            model.footer = t.tr("\(paste) 粘贴 · \(terms.backspace) 删字 · Esc 清除", "\(paste) paste · \(terms.backspace) delete · Esc clear")
            return
        }
        model.footer =
            composer.questionHighlight != nil
            ? t.tr("\(key) 看保存的答案 · ↑↓ 选择 · Esc 清除", "\(key) show the saved answer · ↑↓ choose · Esc clear")
            : digits
                ? t.tr("数字选择 · ↑↓ 选择 · \(paste) 粘贴 · Esc 清除", "Digits pick · ↑↓ choose · \(paste) paste · Esc clear")
                : t.tr("\(key) 提问 · ↑↓ 选择 · Esc 清除", "\(key) ask · ↑↓ choose · Esc clear")
    }

    func askRow(_ action: OneAt.Action, _ composer: Composer) -> PanelModel.Row {
        let doIt = t.tr("执行", "do it"), icon = IconToken.command(.question)
        guard action == .askFront else {
            let name = composer.commandPrefix + Command.question.name
            let comment = composer.offersAhead ? t.tr("只发送你打的字", "Only what you typed") + " · " + name : name
            return PanelModel.Row(label: "", text: t.tr("问 AI", "Ask AI"), comment: comment, kind: .candidate, icon: icon, action: doIt)
        }
        if let unavailable = composer.oneAtUnavailable(.askFront) {
            return PanelModel.Row(
                label: "", text: t.tr("问 AI · 带上眼前的内容", "Ask AI · with what's in front"),
                comment: unavailable.reason(t), kind: .original, icon: icon,
                pickable: false, saysWhy: true)
        }
        let comment =
            composer.aheadContext.map { front in
                ([front.chip(t, limit: FrontContext.limit(composer.provider))] + (front.contentsNote(t).map { [$0] } ?? []))
                    .joined(separator: " · ")
            } ?? FrontContext.reading(t)
        return PanelModel.Row(
            label: "", text: t.tr("问 AI · 带上眼前的内容", "Ask AI · with what's in front"), comment: comment,
            kind: .candidate, icon: icon, action: doIt)
    }
}
