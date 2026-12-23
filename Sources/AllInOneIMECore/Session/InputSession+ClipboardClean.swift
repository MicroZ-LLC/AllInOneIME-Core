import Foundation

extension InputSession {
    func clipboardOptionTap(_ change: ModifierChange) -> Bool? {
        guard clipboard.shown, case let .modifier(kind, _) = change.key, kind == composer.modifierRoles.actionTap else { return nil }
        if composer.optionTapUnderPanel(key: change.key, modifiers: change.modifiers, timestamp: change.timestamp) {
            clipboardCleanSwitch()
        }
        return composer.tookModifierChange
    }

    private func clipboardCleanSwitch() {
        let count = clipboard.rows.count
        let window = ListPage.window(first: ListPage.first(top: clipboard.top, chosen: clipboard.chosen, count: count), count: count)
        let kind = clipboardCleanKind(window)
        guard !clipboard.putOnFound, clipboard.clean || kind != nil else { return }
        clipboard.clean.toggle()
        clipboard.first = false
        let t = InterfaceWords(language: UIText.language)
        if !clipboard.clean {
            clipboard.cleanSaid = t.tr("原文", "Original")
        } else if kind == .tracking {
            clipboard.cleanSaid = t.tr("没有跟踪参数的链接", "Link without tracking")
        } else {
            clipboard.cleanSaid = t.tr("没有格式的文字", "Text without formatting")
        }
        emit(.panel(clipboardPanel()))
    }

    func clipboardCleaned(_ row: ClipboardHistoryField.Row) -> PasteCleaning.Cleaned? {
        guard case let .text(text, _) = row else { return nil }
        if let known = clipboard.cleaned[text] { return known }
        let cleaned = PasteCleaning.cleaned(text)
        clipboard.cleaned.updateValue(cleaned, forKey: text)
        return cleaned
    }

    func clipboardShownRow(_ row: ClipboardHistoryField.Row) -> ClipboardHistoryField.Row {
        guard clipboard.clean, case let .text(_, copiedAt) = row, let cleaned = clipboardCleaned(row) else { return row }
        return .text(cleaned.text, copiedAt: copiedAt)
    }

    private func clipboardCleanKind(_ window: Range<Int>) -> PasteCleaning.Kind? {
        let chosen = window.contains(clipboard.chosen) ? [clipboard.chosen] : []
        for index in chosen + Array(window) {
            if let cleaned = clipboardCleaned(clipboard.rows[index]) { return cleaned.kind }
        }
        return nil
    }

    func clipboardCleanHint(_ window: Range<Int>, in t: InterfaceWords) -> String? {
        guard !clipboard.rows.isEmpty, !clipboard.first else { return nil }
        let tap = Platform.current.terms.actionTap
        if clipboard.clean { return t.tr("\(tap) 显示原文", "\(tap) show original") }
        switch clipboardCleanKind(window) {
        case .formatting?: return t.tr("\(tap) 去掉格式", "\(tap) remove formatting")
        case .tracking?: return t.tr("\(tap) 去掉跟踪参数", "\(tap) remove tracking")
        case nil: return nil
        }
    }

    static func footer(_ footer: String, with hint: String?) -> String {
        guard let hint else { return footer }
        var parts = footer.components(separatedBy: " · ")
        parts.insert(hint, at: min(1, parts.count))
        return parts.joined(separator: " · ")
    }
}
