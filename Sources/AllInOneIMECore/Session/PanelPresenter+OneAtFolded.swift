import Foundation

extension PanelPresenter {
    func folding(_ model: PanelModel, _ composer: Composer) -> PanelModel {
        guard composer.oneAtFolded else { return model }
        var model = model
        model.folded = composer.oneAtTypesWords ? typingWords(model, composer) : oneRow(model, composer)
        return model
    }

    func plainFooter(_ composer: Composer) -> String {
        guard composer.wordsToPick else { return t.tr("\(terms.enter) 放进去", "\(terms.enter) puts it in") }
        return composer.magicChord.map { MagicKeyText.pinyinFooter(chord: $0, language: language) }
            ?? t.tr("空格 选词 · 开头打 @ 用命令", "Space picks · type @ first for commands")
            .replacingOccurrences(of: "@", with: composer.commandTrigger)
    }

    func lettersFooter(_ composer: Composer) -> String {
        composer.typesZhuyin
            ? t.tr("空格 选词 · \(terms.enter) 放进去", "Space picks · \(terms.enter) puts it in")
            : t.tr("空格 选词 · \(terms.enter) 字母原样", "Space picks · \(terms.enter) letters as typed")
    }

    func followUpFooter(_ composer: Composer, _ rest: String) -> String { lettersFooter(composer) + " · " + rest }

    func refineFooter(_ composer: Composer) -> String {
        let refine = terms.shiftEnter
        return followUpFooter(composer, t.tr("\(refine) 按这句修改结果 · Esc 清除拼音", "\(refine) refine · Esc clear the pinyin"))
    }

    func pickingFooter(_ key: String, _ does: String) -> String {
        t.tr("空格 选词 · \(key) \(does)", "Space picks · \(key) to \(does)")
    }

    private func typingWords(_ list: PanelModel, _ composer: Composer) -> PanelModel {
        let state = composer.engineState
        var model = list
        (model.rows, model.highlighted) = (state.candidates.map(Self.candidateRow), state.candidates.isEmpty ? nil : state.highlighted)
        (model.candidates, model.candidatesHighlighted, model.candidatesHint) = (nil, 0, nil)
        (model.horizontal, model.showsSettings, model.status) = (composer.horizontalCandidates, false, .none)
        (model.hints, model.detail, model.picksWords) = ([], nil, true)
        model.footer = typingFooter(list, composer)
        if state.pageNumber > 0 || !state.isLastPage {
            model.detail = t.tr("第 \(state.pageNumber + 1) 页", "page \(state.pageNumber + 1)")
        }
        expandedCandidates(composer, into: &model)
        if let moreHint, composer.oneAtNamed != nil, composer.oneAtRows.count > 1 { model.detail = moreHint }
        model.detail = notice ?? detail(model.detail, whileReading: composer)
        for index in model.rows.indices { model.rows[index].choice = index }
        return model
    }

    private func typingFooter(_ list: PanelModel, _ composer: Composer) -> String {
        guard let named = composer.oneAtNamed else { return lettersFooter(composer) }
        let row = list.highlighted.flatMap { list.rows.indices.contains($0) ? list.rows[$0] : nil }
        let does: String
        switch named {
        case let .command(command): does = shownName(command, composer)
        case let .insert(insert): does = [row?.action, insert.text].compactMap { $0 }.joined(separator: " ")
        default: does = row?.text ?? ""
        }
        guard let command = composer.oneAtSpelledOut else { return pickingFooter(terms.enter, does) }
        let enter = terms.enter, spelled = shownName(command, composer)
        if spelled == does { return t.tr("空格 / \(enter) \(does)", "Space / \(enter) to \(does)") }
        return t.tr("空格 \(spelled) · \(enter) \(does)", "Space for \(spelled) · \(enter) to \(does)")
    }

    private func shownName(_ command: Command, _ composer: Composer) -> String {
        command == .lockKeyboard ? t.lockKeyboard : composer.commandPrefix + command.name
    }

    private func oneRow(_ list: PanelModel, _ composer: Composer) -> PanelModel {
        guard let place = list.highlighted, list.rows.indices.contains(place) else { return list }
        var model = list
        (model.rows, model.highlighted) = ([list.rows[place]], 0)
        model.hints.removeAll { $0.key == pickByNumber }
        model.detail = notice ?? detail(moreHint, whileReading: composer)
        return model
    }

    private var moreHint: String? { config.keyHints ? "↓ " + t.tr("更多", "more") : nil }
}
