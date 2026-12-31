import Foundation

extension PanelPresenter {
    func chatModel(for composer: Composer) -> PanelModel {
        var model = PanelModel()
        model.transcript = true
        let rounds = composer.chatRounds
        let picks = composer.chatPicks
        let answering: Bool
        if case .translating = composer.phase { answering = true } else { answering = false }
        let (rows, rowOf, current) = chatRows(rounds, picks: picks, ai: composer.isAIChat ? aiRows(composer) : nil)
        model.rows = rows
        model.highlighted = composer.chatHighlight.flatMap { rowOf[$0] }
        let inserts = composer.chatSelected == nil ? composer.chatInsertChoice.flatMap { rowOf[$0] } : nil
        model.chat = PanelModel.Chat(
            title: chatTitle(composer), current: current,
            earlier: rounds.count > 1 ? "↑ " + roundName(rounds.count - 1) : nil,
            inserts: inserts, insertKey: terms.shiftEnter,
            placeholder: composer.isAIChat ? t.tr("接着说…", "Follow up…") : t.tr("接着问…", "Ask a follow-up…"),
            selection: composer.chatSelected.flatMap { Self.stillSelected($0, in: rows) },
            continueButton: composer.showsHandoff ? nil : composer.continueTarget.map { continueButton($0, composer) })
        if hidden > 0 {
            let original = rounds.first?.question ?? ""
            for (index, choice) in picks.enumerated() where choice.isComplete && Redaction.isAltered(choice.text, original: original) {
                if let row = rowOf[index] { model.rows[row].comment = PanelRedaction.changed(language: language) }
            }
        }
        if composer.showsHandoff {
            model.handoff = PanelModel.Handoff(
                title: t.tr("在别的 AI 里接着聊", "Continue in another AI"),
                choices: numbered(
                    composer.handoffShown.map {
                        PanelModel.Handoff.Choice(
                            shortcut: "",
                            name: SessionText.shortName(
                                $0, picked: agent, custom: agentCommand,
                                session: composer.questionSessionAgent, language: language))
                    }))
            model.input = composer.refineLine.map { _ in Self.lineInput(composer) }
        } else if composer.typesRefine {
            model.input = Self.lineInput(composer)
        }
        model.header =
            [SessionText.selectionHeader(composer, language: language)].compactMap { $0 }
            + SessionText.followUpHeader(composer, language: language)
        if let error = composer.refineError { model.status = .error(error) }
        let waiting = composer.isAIChat ? aiLoading(composer) : t.tr("AI 回答中…", "Answering…")
        if answering, rounds.last?.answer.isEmpty ?? true, rounds.last?.versions.isEmpty ?? true || !composer.isAIChat {
            model.status = .loading(waiting)
        }
        chatFooter(composer, waiting: answering ? waiting : nil, into: &model)
        chatDetail(composer, answering: answering, into: &model)
        candidatesLine(composer, into: &model)
        return model
    }

    static func lineInput(_ composer: Composer) -> PanelModel.Input {
        let shown = composer.refineLineShown
        return PanelModel.Input(text: shown.text, caret: shown.caret, selection: shown.selection)
    }

    static func stillSelected(_ selected: ChatTextSelection, in rows: [PanelModel.Row]) -> ChatTextSelection? {
        rows.indices.contains(selected.row) && rows[selected.row].copiedText(selected.range) == selected.text ? selected : nil
    }

    func continueButton(_ target: ChatHandoff.Destination, _ composer: Composer) -> PanelModel.Chat.ContinueButton {
        let session = composer.questionSessionAgent
        let full = SessionText.shortName(target, picked: agent, custom: agentCommand, session: session, language: language)
        let app = [ChatHandoff.Destination.claudeApp: AgentKind.claude.displayName(), .codexApp: SessionAgent.codex.displayName][target]
        let name = target == .claudeSession ? session.shortName : app ?? target.agent?.displayName(custom: agentCommand) ?? full
        let said = target == .copy ? t.tr("复制对话", "Copy the conversation") : t.tr("在 \(name) 中继续", "Continue in \(name)")
        let all = terms.command(terms.enter)
        let hint = t.tr("\(full) · \(all) 看所有可以接着聊的地方", "\(full) · \(all) for every place to continue")
        return PanelModel.Chat.ContinueButton(label: target == .copy ? said : "↗ " + said, accessibilityLabel: said, hint: hint)
    }

    func roundName(_ number: Int) -> String { t.tr("第 \(number) 轮", "Round \(number)") }

    func chatTitle(_ composer: Composer) -> String {
        if composer.isAIChat { return aiChatTitle(composer) }
        if composer.showsSavedAnswer { return withRound(t.tr("保存的回答", "Saved answer"), composer.chatRound) }
        let session = answer.map { $0.by.agent } ?? (composer.questionSession ? composer.questionSessionAgent : nil)
        return withRound(session?.shortName ?? modelName, composer.chatRound)
    }

    func withRound(_ header: String, _ round: Int) -> String { round > 1 ? header + " · " + roundName(round) : header }

    func chatRows(
        _ rounds: [QuestionChat.Round], picks: [Composer.Choice],
        ai aiCommand: AIRows? = nil
    ) -> (rows: [PanelModel.Row], rowOf: [Int: Int], current: Int) {
        func line(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ↵ ") }
        let you = t.tr("你", "You"), ai = "AI", asked = t.tr("问：", "Q: "), said = t.tr("答：", "A: ")
        var rows: [PanelModel.Row] = [], rowOf: [Int: Int] = [:], current = 0
        var index = 0
        func add(_ row: PanelModel.Row) {
            var row = row
            let choice = picks.indices.contains(index) ? picks[index] : nil
            (row.label, row.isComplete, row.pickable, row.choice) = (
                choice?.label ?? "", choice?.isComplete ?? true,
                choice.map(Composer.picks) ?? false, index
            )
            rowOf[index] = rows.count
            rows.append(row)
            index += 1
        }
        for (place, round) in rounds.enumerated() {
            let latest = place == rounds.count - 1, kind: PanelModel.Row.Kind = latest ? .translation : .original
            if latest { current = rows.count }
            let name = rounds.count > 1 ? roundName(place + 1) : nil
            rows.append(
                PanelModel.Row(
                    label: "", text: asked + SessionText.preview(round.question, limit: Self.latestLimit), kind: kind,
                    pickable: false, chatLine: .question(badge: you, prefix: asked, round: name)))
            let answer = PanelModel.Row(
                label: "", text: said + SessionText.preview(round.answer, limit: Self.latestLimit), kind: kind,
                chatLine: .answer(badge: ai, prefix: said))
            guard !round.versions.isEmpty || aiCommand != nil else {
                add(answer)
                continue
            }
            if !round.answer.isEmpty || aiCommand != nil && !latest {
                var aiLine = answer
                if round.answer.isEmpty { aiLine.text = said + aiSaid(round.versions.count) }
                aiLine.pickable = false
                rows.append(aiLine)
            }
            for (number, version) in round.versions.enumerated() {
                let shown = aiCommand == nil ? version : AICommand.labelled(version).text
                add(
                    PanelModel.Row(
                        label: "",
                        text: latest
                            ? SessionText.preview(shown, limit: Self.latestLimit)
                            : SessionText.preview(line(shown), limit: Self.earlierLimit),
                        comment: aiCommand?.label(round: place, version: number, of: version) ?? "",
                        kind: kind, chatLine: .version, compact: !latest))
            }
            if latest, let original = aiCommand?.original {
                add(
                    PanelModel.Row(
                        label: "", text: SessionText.preview(original, limit: Self.latestLimit), comment: t.tr("原文", "Original"),
                        kind: kind, chatLine: .version))
            }
        }
        return (rows, rowOf, current)
    }

    func chatPickDigits(_ rounds: [QuestionChat.Round]) -> String {
        let versions = rounds.last?.versions.count ?? 0
        let last = min(versions > 0 ? versions : max(rounds.count, 1), 9)
        return last == 1 ? "1" : "1–\(last)"
    }

    private func chatFooter(_ composer: Composer, waiting: String?, into model: inout PanelModel) {
        let copy = terms.copy, again = terms.again, enter = terms.enter, shiftEnter = terms.shiftEnter
        let pick = composer.isAIChat ? aiPickDigits(composer.chatPicks) : chatPickDigits(composer.chatRounds)
        let footers = chatFooters(savedAnswer: composer.showsSavedAnswer, pick: pick)
        let composing = composer.refineIsComposing && !composer.showsHandoff
        if composing, composer.wordsToPick {
            model.footer = followUpFooter(composer, footers.composing)
        } else if let selected = chatSelectionFooter(composer) {
            model.footer = selected
        } else if let waiting {
            model.footer = waiting + t.tr(" · 可以接着打下一个问题 · Esc 关闭", " · type the next question meanwhile · Esc close")
        } else if composer.showsHandoff {
            model.footer =
                pickByNumber + " " + t.tr("接着聊", "continue")
                + (composer.refineLine == nil ? "" : t.tr("，打的字一起带过去", ", with what you typed"))
                + footers.handoff
        } else if composer.showsSavedAnswer, composer.refineLine == nil {
            model.footer =
                composer.refinements.isEmpty && composer.chatRounds.last?.versions.isEmpty != false
                ? t.tr(
                    "\(enter) 追问 · \(shiftEnter) 上屏 · \(again) 重新问 · \(copy) 复制 · Esc 返回",
                    "\(enter) ask · \(shiftEnter) insert · \(again) re-ask · \(copy) copy · Esc back")
                : t.tr(
                    "\(enter) 追问 · \(shiftEnter) 上屏 · \(pick) 选 · \(again) 重新问 · \(copy) 复制 · Esc 返回",
                    "\(enter) ask · \(shiftEnter) insert · \(pick) pick · \(again) re-ask · \(copy) copy · Esc back")
        } else {
            model.footer = footers.idle
        }
        sayWhatEscapeDoes(composer, into: &model)
        if composing { followUpComposing(footer: model.footer, into: &model) }
    }

    private func sayWhatEscapeDoes(_ composer: Composer, into model: inout PanelModel) {
        var parts = model.footer.components(separatedBy: " · ")
        guard parts.last?.hasPrefix("Esc ") == true else { return }
        if composer.chatHighlight != nil || chatSelectionFooter(composer) != nil {
            parts[parts.count - 1] = t.tr("Esc 取消选中", "Esc deselect")
        } else if composer.refineLine != nil {
            parts[parts.count - 1] = t.tr("Esc 清除", "Esc clear")
        }
        model.footer = parts.joined(separator: " · ")
    }

    private func chatDetail(_ composer: Composer, answering: Bool, into model: inout PanelModel) {
        var details: [String] = []
        if hidden > 0, !composer.showsSavedAnswer { details.append(PanelRedaction.hiddenLine(hidden, language: language)) }
        if shortened, !composer.showsSavedAnswer { details.append(t.tr("前面几轮已缩短", "earlier rounds shortened")) }
        if let note, !composer.showsSavedAnswer { details.append(note) }
        if let answer, !composer.showsSavedAnswer {
            let said = answerDetail(answer)
            if !said.isEmpty { details.append(said) }
        }
        if !answering {
            if let date = composer.savedAnswerDate {
                details.append(t.tr("\(t.ago(date))保存", "saved \(t.ago(date))"))
            } else if let time {
                details.append(time)
            }
        }
        model.detail = details.isEmpty ? nil : details.joined(separator: " · ")
        if let notice { model.detail = notice }
    }
}
