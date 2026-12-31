import Foundation

extension InputSession {
    func clipboardPanel(beside active: Composer? = nil) -> PanelModel? {
        let filtered = !clipboard.filter.isEmpty
        guard clipboard.shown, !clipboard.rows.isEmpty || filtered else { return nil }
        let t = InterfaceWords(language: UIText.language)
        let all = clipboard.rows.count, paged = ListPage.turns(all)
        let window = ListPage.window(first: ListPage.first(top: clipboard.top, chosen: clipboard.chosen, count: all), count: all)
        let selection = all == 0 ? [] : clipboardSelection()
        let texts = selection.filter { !clipboard.rows[$0].isImage && clipboard.rows[$0] != .permission }
        let selected = selection.count > 1 ? Set(texts) : []
        let now = services.clipboardHistory.now()
        let passes = clipboard.command || clipboard.passesPasteKey
        let command = clipboardCommandPanel(active ?? composer)
        let length = command == nil ? Self.clipboardRowLength : Self.clipboardRowLengthBeside
        let rows = window.map { index in
            let row = clipboardShownRow(clipboard.rows[index])
            let (text, comment) = Self.clipboardRowText(row, now: now, passesPasteKey: passes, length: length, in: t)
            var shown = PanelModel.Row(
                label: selected.contains(index) ? "✓" : "", text: text, comment: comment, kind: .candidate,
                icon: Self.clipboardRowIcon(row), pickable: row != .permission, choice: index,
                fullText: row.fullText)
            shown.previewsOriginal =
                clipboard.rows[index].fullText.map {
                    ClipboardTextPreview.goesBeyondRow($0, rowLength: length)
                } ?? false
            return shown
        }
        let footer = Self.footer(clipboardFooter(rows: all, selecting: !selected.isEmpty, in: t), with: clipboardCleanHint(window, in: t))
        var detail = t.tr("剪贴板", "Clipboard")
        if !selected.isEmpty { detail += t.tr(" · 已选 \(selected.count) 条", " · \(selected.count) selected") }
        if filtered, clipboard.found == clipboard.filter {
            detail +=
                all == 0
                ? t.tr(" · 没有匹配", " · no match")
                : all == 1 ? t.tr(" · 1 条匹配", " · 1 match") : t.tr(" · \(all) 条匹配", " · \(all) matches")
        }
        if let position = ListPage.position(window, count: all) { detail += " · " + position }
        let highlighted = window.contains(clipboard.chosen) ? clipboard.chosen - window.lowerBound : nil
        let input =
            filtered ? PanelModel.Input(prompt: t.tr("筛选 › ", "filter › "), text: clipboard.filter, caret: clipboard.filter.count) : nil
        var model = PanelModel(rows: rows, highlighted: highlighted, input: input, footer: footer, detail: notice ?? detail)
        model.said = clipboard.cleanSaid
        model.keepsWidth = clipboardKeepsWidth(window)
        model.commandPanel = command
        return keyHinted(model)
    }

    private func clipboardCommandPanel(_ composer: Composer) -> PanelModel? {
        guard clipboard.command, composer.wantsPanel else { return nil }
        var panel = panelPresenter().model(for: composer).withoutKeyHints.shown
        if panel.input == nil { panel.input = SessionText.panelInput(composer) }
        if case .hint = panel.status, composer.draftCommand != nil { panel.status = .none }
        panel.highlighted = nil
        return panel
    }

    private func clipboardKeepsWidth(_ window: Range<Int>) -> Bool {
        let rows = Array(clipboard.rows[window])
        if clipboard.widthSetBy?.rows != rows { clipboard.widthSetBy = (rows, clipboard.clean) }
        return clipboard.widthSetBy?.clean != clipboard.clean
    }

    static func byteSize(_ bytes: Int, language: String = UIText.language) -> String {
        let megabyte = 1024.0 * 1024.0
        if Double(bytes) >= megabyte {
            let size = String(format: "%.1f", Double(bytes) / megabyte)
            let comma = ["de", "fr", "es", "pt"].contains { language.hasPrefix($0) }
            return (comma ? size.replacingOccurrences(of: ".", with: ",") : size) + " MB"
        }
        return "\(max(1, Int((Double(bytes) / 1024).rounded()))) KB"
    }

    static func clipboardRowIcon(_ row: ClipboardHistoryField.Row) -> IconToken? {
        switch row {
        case let .keptImage(image, _):
            return IconToken(image.thumbnail.map { .image(path: $0, fallback: .image) } ?? .builtin(.image), color: .gray)
        case .image:
            return IconToken(.image, color: .gray)
        case .text, .permission:
            return nil
        }
    }

    static let clipboardRowLength = 80
    static let clipboardRowLengthBeside = 28

    static func clipboardRowText(
        _ row: ClipboardHistoryField.Row, now: Date, passesPasteKey: Bool,
        length: Int = clipboardRowLength, in t: InterfaceWords
    ) -> (text: String, comment: String) {
        let terms = Platform.current.terms
        switch row {
        case let .keptImage(image, copiedAt):
            let when = RelativeTime.ago(copiedAt, now: now, language: t.language, style: .short)
            let comment = byteSize(image.bytes, language: t.language) + " · " + when
            return (
                t.tr("图片 \(image.width) × \(image.height)", "Image \(image.width) × \(image.height)"),
                passesPasteKey ? comment : comment + t.tr(" · \(terms.enter) 放到剪贴板", " · \(terms.enter) puts it on the clipboard")
            )
        case .image:
            return (
                t.tr("剪贴板里的图片", "Image on the clipboard"),
                passesPasteKey ? "" : t.tr("已在剪贴板上", "on the clipboard already")
            )
        case .permission:
            return (
                t.tr("要记下历史，请允许「从其他App粘贴」", "To keep a history, allow Paste from Other Apps"),
                t.tr("\(terms.enter) 打开「隐私与安全性」", "\(terms.enter) opens Privacy & Security")
            )
        case let .text(text, copiedAt):
            let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).split(
                omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            let first = String(lines.first ?? "").map {
                $0.isWhitespace || $0.unicodeScalars.contains { $0.properties.generalCategory == .control } ? " " : String($0)
            }
            .joined().trimmingCharacters(in: .whitespaces)
            let shown = first.count > length ? String(first.prefix(length)) + "…" : first
            let more = lines.count - 1
            let size =
                more == 1
                ? t.tr("+1 行", "+1 line")
                : more > 1
                    ? t.tr("+\(more) 行", "+\(more) lines")
                    : text.count == 1 ? t.tr("1 字", "1 char") : t.tr("\(text.count) 字", "\(text.count) chars")
            let when =
                copiedAt.map { RelativeTime.ago($0, now: now, language: t.language, style: .short) }
                ?? t.tr("剪贴板里的", "on the clipboard")
            return (shown, size + " · " + when)
        }
    }
}
