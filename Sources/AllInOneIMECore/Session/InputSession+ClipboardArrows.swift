import Foundation

extension InputSession {
    func clipboardSideArrow(_ event: KeyEvent) -> Bool? {
        guard event.key == .arrow(.left) || event.key == .arrow(.right) else { return nil }
        if clipboard.filter.isEmpty {
            guard ListPage.turns(clipboard.rows.count) else { return nil }
            clipboardTookKey()
            if !clipboard.command { emit(.rowsTookKey) }
            if let next = ListPage.turned(event.key == .arrow(.left) ? -1 : 1, first: clipboard.top, count: clipboard.rows.count) {
                (clipboard.top, clipboard.chosen, clipboard.anchor) = (next, next, nil)
            }
            emit(.panel(clipboardPanel()))
            return true
        }
        guard event.key == .arrow(.right) else { return nil }
        let goesOn = composer.appTakesKeysAfterInsert
        clipboardTookKey()
        let typed = clipboard.filter
        clipboardForget()
        log.notice("clipboard history: the filter put in as typed (\(typed.count) characters)")
        if !goesOn { emit(.rowByKey) }
        emit(.commit(typed))
        lastTyped.forget()
        lastTyped.caretOffsetRead.textPutIn()
        suggestionsBoundary()
        emit(.panel(composer.wantsPanel ? panelModel() : nil))
        return !goesOn
    }

    func clipboardFooter(rows: Int, selecting: Bool, in t: InterfaceWords) -> String {
        Self.shiftNamed(clipboardFooterInSymbols(rows: rows, selecting: selecting, in: t))
    }

    static func shiftNamed(_ footer: String, terms: PlatformTerms = Platform.current.terms) -> String {
        guard terms.keyStyle == .names else { return footer }
        return footer.replacingOccurrences(of: "⇧↑⇧↓", with: terms.shortcut(.shift, "↑↓"))
            .replacingOccurrences(of: "⇧↓", with: terms.shortcut(.shift, "↓"))
    }

    private func clipboardFooterInSymbols(rows: Int, selecting: Bool, in t: InterfaceWords) -> String {
        let terms = Platform.current.terms
        let (enter, backspace) = (terms.enter, terms.backspace)
        let filtered = !clipboard.filter.isEmpty, paged = ListPage.turns(rows)
        if clipboard.first, terms.device == .pc {
            return t.tr(
                "Ctrl+V 再按一次直接粘贴 · 只存在这台电脑上，在设置 →「打字」里可以关掉",
                "Ctrl+V again pastes as usual · Kept on this PC only; turn it off in Settings → Typing")
        }
        if terms.device == .pc, rows > 0, !selecting, !filtered {
            return clipboardFilters
                ? t.tr(
                    "Ctrl+V 再按一次直接粘贴 · \(enter) 放进去 · 打字筛选 · Esc 关闭", "Ctrl+V again pastes · \(enter) insert · type to filter · Esc close")
                : t.tr("Ctrl+V 再按一次直接粘贴 · \(enter) 放进去 · Esc 关闭", "Ctrl+V again pastes · \(enter) insert · Esc close")
        }
        if clipboard.first {
            return t.tr(
                "只存在这台 Mac 上；在设置 →「打字」→「剪贴板历史」里可以关掉",
                "Kept on this Mac only; turn it off in Settings → Typing → Clipboard history")
        }
        if rows == 0 { return t.tr("\(backspace) 删字 · Esc 关闭", "\(backspace) delete · Esc close") }
        if selecting {
            if filtered {
                return t.tr(
                    "\(enter) 一行一条上屏 · ⇧↑⇧↓ 多选 · → 输入筛选的字 · Esc 关闭",
                    "\(enter) insert, one per line · ⇧↑⇧↓ select · → type the filter · Esc close")
            }
            return paged
                ? t.tr("\(enter) 一行一条上屏 · ⇧↑⇧↓ 多选 · ← → 翻页 · Esc 关闭", "\(enter) insert, one per line · ⇧↑⇧↓ select · ← → page · Esc close")
                : t.tr("\(enter) 一行一条上屏 · ⇧↑⇧↓ 多选 · → 或 Esc 关闭", "\(enter) insert, one per line · ⇧↑⇧↓ select · → or Esc close")
        }
        if filtered {
            return t.tr(
                "\(enter) 上屏 · ↑↓ 选择 · ⇧↓ 多选 · → 输入筛选的字 · Esc 关闭",
                "\(enter) insert · ↑↓ choose · ⇧↓ select more · → type the filter · Esc close")
        }
        guard clipboardFilters else {
            return paged
                ? t.tr(
                    "\(enter) 上屏 · ↑↓ 选择 · ← → 翻页 · ⇧↓ 多选 · Esc 关闭", "\(enter) insert · ↑↓ choose · ← → page · ⇧↓ select more · Esc close")
                : t.tr("\(enter) 上屏 · ↑↓ 选择 · ⇧↓ 多选 · → 或 Esc 关闭", "\(enter) insert · ↑↓ choose · ⇧↓ select more · → or Esc close")
        }
        return paged
            ? t.tr(
                "\(enter) 上屏 · ↑↓ 选择 · ← → 翻页 · 打字筛选 · ⇧↓ 多选 · Esc 关闭",
                "\(enter) insert · ↑↓ choose · ← → page · type to filter · ⇧↓ select more · Esc close")
            : t.tr(
                "\(enter) 上屏 · ↑↓ 选择 · 打字筛选 · ⇧↓ 多选 · → 或 Esc 关闭",
                "\(enter) insert · ↑↓ choose · type to filter · ⇧↓ select more · → or Esc close")
    }
}
