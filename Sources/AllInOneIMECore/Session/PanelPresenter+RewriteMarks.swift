import Foundation

extension PanelModel {
    public struct RowMarks: Equatable, Sendable {
        public var changed: [Range<Int>]
        public var warned: [Range<Int>]
        public var note: String
        public var spoken: String

        public init(changed: [Range<Int>], warned: [Range<Int>] = [], note: String = "", spoken: String = "") {
            self.changed = changed
            self.warned = warned
            self.note = note
            self.spoken = spoken
        }
    }
}

extension PanelPresenter {
    static let rewriteNotesShown = 2

    func markingRewrites(_ model: PanelModel, _ composer: Composer) -> PanelModel {
        guard composer.activeCommand?.preset == .improve || composer.activeCommand == .edit, composer.isLevelTwo, !composer.showsSavedAnswer else { return model }
        let chat = composer.isQuestionChat
        let choices = chat ? composer.chatPicks : composer.choices
        let typed = composer.activeCommand == .edit
        var model = model
        for (place, row) in model.rows.enumerated() {
            let index = chat ? row.choice : place
            guard !chat || row.chatLine == .version && !row.compact, let index, choices.indices.contains(index),
                  choices[index].isComplete, choices[index].kind.isMarked || typed && choices[index].kind != .original else { continue }
            model.rows[place].marks = marks(of: choices[index].text, shown: row.text, composer)
        }
        return model
    }

    private func marks(of version: String, shown: String, _ composer: Composer) -> PanelModel.RowMarks? {
        let asked = composer.askedSelectionText != nil && !composer.sentWords.isEmpty ? [composer.sentWords] : []
        let result = composer.rewriteCheck(original: composer.originalText, rewrite: version,
                                           instructions: asked + composer.refinements.map(\.instruction))
        let visible = shown.hasPrefix(version) ? version.count : zip(shown, version).prefix { $0 == $1 }.count
        let inside = { (range: Range<Int>) in range.upperBound <= visible }
        let marks = PanelModel.RowMarks(changed: result.changed.filter(inside),
                                        warned: result.warnings.compactMap(\.range).filter(inside),
                                        note: note(result.warnings), spoken: spoken(result.warnings))
        return marks.changed.isEmpty && result.warnings.isEmpty ? nil : marks
    }

    private func note(_ warnings: [RewriteCheck.Warning]) -> String {
        var notes = warnings.prefix(Self.rewriteNotesShown).compactMap { warning -> String? in
            switch (warning.before, warning.after) {
            case let (before?, after?): return before + " → " + after
            case let (before?, nil): return t.tr("少了 \(before)", "missing \(before)")
            case let (nil, after?): return t.tr("多了 \(after)", "added \(after)")
            case (nil, nil): return nil
            }
        }
        if warnings.count > Self.rewriteNotesShown { notes.append("+\(warnings.count - Self.rewriteNotesShown)") }
        return notes.joined(separator: " · ")
    }

    private func spoken(_ warnings: [RewriteCheck.Warning]) -> String {
        let said = warnings.compactMap { warning -> String? in
            switch (warning.before, warning.after) {
            case let (before?, after?): return t.tr("\(before)变成了\(after)", "\(before) became \(after)")
            case let (before?, nil): return t.tr("少了\(before)", "\(before) was dropped")
            case let (nil, after?): return t.tr("多了\(after)", "\(after) was added")
            case (nil, nil): return nil
            }
        }
        guard !said.isEmpty else { return "" }
        let list = said.joined(separator: t.tr("；", "; "))
        return t.tr("注意：\(list)", "Check: \(list)")
    }
}

extension Composer.Choice.Kind {
    fileprivate var isMarked: Bool { self == .version || isRewrite }
}

extension Composer {
    func rewriteCheck(original: String, rewrite: String, instructions: [String]) -> RewriteCheck.Result {
        let key = [original, rewrite] + instructions
        if let known = replyState.rewriteChecks[key] { return known }
        let result = RewriteCheck.compare(original: original, rewrite: rewrite, instructions: instructions)
        replyState.rewriteChecks[key] = result
        return result
    }
}
