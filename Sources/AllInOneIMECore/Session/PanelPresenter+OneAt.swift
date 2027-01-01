import Foundation

extension PanelPresenter {
    func oneAtPanel(_ composer: Composer, into model: inout PanelModel) {
        let all = composer.oneAtRows, first = composer.oneAtFirstVisible
        model.showsSettings = true
        model.rows = numbered(composer.oneAtVisible.map { oneAtRow($0, composer) })
        model.highlighted = all.isEmpty ? nil : composer.oneAtHighlighted - first
        if all.count > Composer.oneAtRowsShown { model.detail = "\(first + 1)–\(first + model.rows.count) / \(all.count)" }
        let enter = terms.enter, lone = composer.draft == composer.commandTrigger && !composer.engineState.isComposing
        let stays = composer.selectionStays
        let kept = t.tr("\(enter) 执行 · ↑↓ 选择 · Esc 取消，选中的文字不变", "\(enter) do it · ↑↓ choose · Esc cancel, the selection stays")
        let asTyped = t.tr("\(enter) 执行 · ↑↓ 选择 · Esc 原样输入", "\(enter) do it · ↑↓ choose · Esc as typed")
        if all.isEmpty, !stays, lone || composer.draft != composer.commandTrigger {
            model.footer =
                lone
                ? t.tr("\(enter) 原样输入 · Esc 取消", "\(enter) as typed · Esc cancel")
                : t.tr("\(enter) / Esc 原样输入", "\(enter) / Esc as typed")
        } else if composer.engineState.isComposing {
            model.footer =
                composer.engineState.candidates.isEmpty
                ? stays ? kept : asTyped
                : t.tr("空格 选词 · \(enter) 执行选中的一行 · ↑↓ 选择", "Space picks a word · \(enter) do the highlighted row · ↑↓ choose")
            model.hints = [PanelModel.Hint("Esc", t.tr("交还给 App", "back to the app"))]
        } else if stays {
            model.footer = kept
        } else if lone {
            model.footer = t.tr(
                "打命令名，或者想做的事 · \(enter) / Tab 选 · ↑↓ 选择 · Esc 取消",
                "Type a command's name, or what you want · \(enter) / Tab pick · ↑↓ choose · Esc cancel")
        } else {
            model.footer = asTyped
        }
        if !all.isEmpty || stays, !composer.engineState.isComposing {
            model.hints = [PanelModel.Hint("→", t.tr("交还给 App", "back to the app"))]
        }
        if composer.oneAtStatsHighlighted {
            let words = WeekStatsWords(language: language), copy = terms.copy
            model.footer = "\(enter) \(words.openStats) · \(copy) \(words.copyImageHint) · Esc \(words.cancel)"
            model.hints = [
                PanelModel.Hint(enter, words.openStats), PanelModel.Hint(copy, words.copyImageHint),
                PanelModel.Hint("Esc", words.cancel),
            ]
        }
        if !model.rows.isEmpty { model.hints.append(PanelModel.Hint(pickByNumber, t.tr("选", "pick", key: "oneAt.pickByPlace"))) }
        model.hints = model.withEscape(model.hints)
        if let hint = frontHint(composer) { model.status = .hint(hint) }
    }

    func detail(_ detail: String?, whileReading composer: Composer) -> String? {
        guard composer.readsSelection else { return detail }
        let reading = t.tr("正在读取选中的文字…", "Reading the selection…")
        return detail.map { $0 + " · " + reading } ?? reading
    }

    func frontHint(_ composer: Composer) -> String? {
        guard composer.aheadSaysUnreadable else { return nil }
        let empty = OneAt.Unavailable.frontEmpty
        return composer.oneAtUnavailable(.askFront) == empty ? empty.reason(t) : FrontContext.cantRead(t, terms: terms)
    }

    private func rowName(_ command: Command, _ composer: Composer) -> String {
        switch command {
        case .settings where composer.oneAtRows.contains(where: \.isSystemSettings): return t.tr("AllInOneIME 设置", "AllInOneIME Settings")
        case .lockKeyboard: return t.lockKeyboard
        default: return command.name
        }
    }

    private func oneAtRow(_ action: OneAt.Action, _ composer: Composer) -> PanelModel.Row {
        typealias Row = PanelModel.Row
        let trigger = composer.commandPrefix
        func named(_ command: Command) -> String { trigger + command.name }
        switch action {
        case let .command(command):
            if command == .stats, let week = weekStats() {
                let text = WeekStatsText(week, language: language)
                return Row(
                    label: "", text: text.atStatsTitle,
                    comment: (text.atStatsComparison.map { $0 + " · " } ?? "") + text.sourceSummary, kind: .candidate,
                    icon: IconToken.command(.stats), action: text.openAction, secondLine: text.sourceSummary)
            }
            if let unavailable = composer.oneAtUnavailable(action) {
                return Row(
                    label: "", text: command.name, comment: unavailable.reason(t), kind: .original,
                    icon: IconToken.command(command), pickable: false, saysWhy: true)
            }
            let runs = command.script?.input == ScriptCommand.Input.none
            let does = command == .lockKeyboard ? t.action(command, input: composer.inputLanguage, config: config) : t.tr("选择", "choose")
            return Row(
                label: "", text: rowName(command, composer),
                comment: Self.withTrigger(t.summary(command, status: command.script.flatMap(scriptStatus), terms: terms), trigger),
                kind: .candidate, icon: IconToken.command(command), action: runs ? t.tr("运行", "run") : does,
                commentDescribes: Command.builtins.contains(command))
        case let .value(value):
            let sum = (composer.oneAt?.text ?? "").trimmingCharacters(in: .whitespaces)
            return Row(
                label: "", text: "= " + value, comment: "", kind: .candidate, action: t.tr("上屏", "insert"),
                lead: sum.isEmpty ? nil : sum)
        case let .open(result):
            let row = SessionText.openRow(result, language: language, terms: terms)
            return Row(
                label: "", text: Self.opening(row.text, t), comment: row.comment + " · " + named(.open),
                kind: .candidate, icon: IconToken.item(result) ?? IconToken.command(.open),
                action: SessionText.openAction(result, t, terms: terms))
        case let .reminder(reminder):
            let when = t.when(reminder)
            return Row(
                label: "", text: t.tr("提醒：\(when) \(reminder.title)", "Reminder: \(when) \(reminder.title)"),
                comment: named(.reminder), kind: .candidate, icon: IconToken.command(.reminder),
                action: t.tr("加到提醒事项", "add to Reminders"))
        case let .chinese(chinese):
            return chineseRow(chinese)
        case let .reselect(row):
            return reselectRow(row)
        case .askFront, .write(.question):
            return askRow(action, composer)
        case let .write(command):
            let (text, name) = (oneAtWriting(command, composer), named(command))
            return Row(
                label: "", text: text, comment: name.lowercased() == text.lowercased() ? "" : name, kind: .candidate,
                icon: IconToken.command(command), action: t.tr("执行", "do it"))
        case let .insert(insert):
            return insertRow(insert)
        case let .lastResult(kept):
            return lastResultRow(kept, trigger)
        case .edit:
            return Row(
                label: "", text: t.tr("按这句话改选中的文字", "Rewrite the selection as it says"), comment: named(.improve),
                kind: .candidate, icon: IconToken.command(.improve), action: t.tr("执行", "do it"))
        }
    }

    private func chineseRow(_ chinese: String) -> PanelModel.Row {
        PanelModel.Row(
            label: "", text: t.tr("转成中文：\(chinese)", "Turn into Chinese: \(chinese)"), comment: "", kind: .candidate,
            icon: IconToken(.scriptInsert, color: .blue), action: t.tr("替换", "replace"))
    }

    private static func opening(_ name: String, _ t: InterfaceWords) -> String {
        let text = t.tr("打开 \(name)", "Open \(name)"), verb = String(text.dropLast(name.count))
        guard text.hasSuffix(name), verb.containsHan, String(name.prefix(1)).containsHan else { return text }
        return verb.trimmingCharacters(in: .whitespaces) + name
    }

    private func insertRow(_ insert: OneAtInsert) -> PanelModel.Row {
        var (text, comment) = (insert.text, "")
        let glyph: IconToken.Glyph
        switch insert.kind {
        case let .glyph(name): (text, glyph) = (name, .emoji(insert.text, fallback: .command))
        case .capitals: (comment, glyph) = (t.tr("大写金额", "Chinese capitals"), .symbol("yensign", fallback: .command))
        case .grouped: (comment, glyph) = (t.tr("千分位", "with commas"), .symbol("yensign", fallback: .command))
        case .date: glyph = .symbol("calendar", fallback: .command)
        }
        return PanelModel.Row(
            label: "", text: text, comment: comment, kind: .candidate,
            icon: IconToken(glyph, color: .gray), action: t.tr("上屏", "insert"))
    }

    private func lastResultRow(_ kept: KeptResult.Summary, _ trigger: String) -> PanelModel.Row {
        let name = trigger + kept.command.name, count = kept.count
        let what: String
        if kept.isAnswer {
            what = count == 1 ? t.tr("1 个回答", "1 answer") : t.tr("\(count) 个回答", "\(count) answers")
        } else {
            what = count == 1 ? t.tr("1 个版本", "1 version") : t.tr("\(count) 个版本", "\(count) versions")
        }
        return PanelModel.Row(
            label: "", text: t.tr("刚才的 \(name) · \(what)", "Last \(name) · \(what)"), comment: "",
            kind: .candidate, icon: IconToken.command(kept.command), action: t.tr("打开", "open"))
    }

    private func oneAtWriting(_ command: Command, _ composer: Composer) -> String {
        switch command.preset {
        case .improve?: return command.presetSummary ?? t.tr("润色", "Improve")
        case .translate?:
            let text = composer.selection?.text ?? composer.oneAt?.text ?? ""
            let plan = WritingPlan.make(.translate, text: text, config: config)
            let targets = ([plan.versions].compactMap { $0 }.filter { $0 != plan.input }) + plan.translations
            guard !targets.isEmpty else { return t.tr("翻译", "Translate") }
            let names = targets.map { t.name($0, typing: config.typedChinese) }.joined(separator: t.tr("、", ", "))
            return t.tr("翻译成\(names)", "Translate into \(names)")
        case nil: break
        }
        switch command {
        case .question: return t.tr("问 AI", "Ask AI")
        case .reply: return t.tr("回复", "Reply")
        default:
            let summary = t.summary(command, terms: terms)
            return summary.isEmpty ? command.name : summary
        }
    }
}
