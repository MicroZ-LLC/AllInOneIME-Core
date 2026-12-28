import Foundation

extension InputSession {
    func oneAtSaidWhy(_ row: Int) -> Bool {
        let panel = panelModel(), rows = panel.shown.rows
        guard !composer.oneAtTypesWords, rows.indices.contains(row), rows[row].saysWhy else { return false }
        perform(composer.oneAtClicked(panel.folded == nil ? row : panel.highlighted ?? row))
        return true
    }
}
