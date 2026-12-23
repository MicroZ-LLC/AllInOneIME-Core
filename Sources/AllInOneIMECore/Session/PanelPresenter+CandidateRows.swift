import Foundation

extension PanelPresenter {
    static func candidateRow(_ candidate: EngineCandidate) -> PanelModel.Row {
        PanelModel.Row(label: candidate.label, text: candidate.text, comment: candidate.comment, kind: .candidate)
    }

    private func offerCandidateRows(_ composer: Composer, into model: inout PanelModel) {
        guard config.keyHints, composer.opensCandidateRows else { return }
        model.detail = "↓ " + t.tr("更多", "more")
    }

    func expandedCandidates(_ composer: Composer, into model: inout PanelModel) {
        offerCandidateRows(composer, into: &model)
        guard let rows = composer.candidateRows else { return }
        var cells: [PanelModel.Row] = []
        for (line, page) in rows.pages.enumerated() {
            let start = cells.count
            cells += page.candidates.map { candidate in
                var cell = Self.candidateRow(candidate)
                if line != rows.current { cell.label = "" }
                return cell
            }
            model.lines.append(start..<cells.count)
            if line == rows.current { model.highlighted = start + page.highlighted }
        }
        model.rows = cells
        model.line = rows.current
        model.footer = InterfaceWords(language: language).tr("← → 移动 · Esc 收起", "← → move · Esc less")
    }
}
