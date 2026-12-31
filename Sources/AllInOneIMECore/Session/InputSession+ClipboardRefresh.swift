import Foundation

extension InputSession {
    func clipboardHistoryChanged() {
        guard clipboard.shown, clipboard.filter.isEmpty, !clipboard.putOnFound, clipboard.anchor == nil,
            clipboard.rows.indices.contains(clipboard.chosen)
        else { return }
        let content: ClipboardContent
        switch clipboard.all.first {
        case .image?: content = .image(Data())
        case let .text(text, nil)?: content = .text(text)
        default: content = .none
        }
        let rows = clipboardRows(content)
        guard !rows.isEmpty, rows != clipboard.all else { return }
        let chosen = clipboard.rows[clipboard.chosen]
        clipboard.chosen = rows.firstIndex(of: chosen) ?? min(clipboard.chosen, rows.count - 1)
        clipboard.top = ListPage.first(top: clipboard.top, chosen: clipboard.chosen, count: rows.count)
        (clipboard.rows, clipboard.all, clipboard.keys) = (rows, rows, nil)
        clipboard.passesPasteKey = rows.contains(where: \.isImage) && services.clipboardHistory.canPassPasteKey()
        clipboard.index?.stop()
        clipboard.index =
            clipboardFilters && !ClipboardFilter.filtersAtOnce(rows) ? ClipboardFilter.Index(rows, language: UIText.language) : nil
        log.notice("clipboard history: shown anew (\(rows.count) rows)")
        emit(.panel(clipboardPanel()))
    }
}
