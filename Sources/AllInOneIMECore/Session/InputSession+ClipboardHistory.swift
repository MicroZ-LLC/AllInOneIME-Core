import Foundation

extension InputSession {

    public func isPasteAnywhere(_ event: KeyEvent) -> Bool {
        guard let paste = composer.modifierRoles.pasteAnywhere else { return false }
        return event.modifiers.subtracting(.capsLock).subtracting(.sides) == Modifiers.kind(paste)
            && event.charactersIgnoringModifiers.lowercased() == "v"
    }

    func clipboardOpensIn() -> Bool? {
        let state = services.clipboardHistory.state()
        guard services.loadSettings().clipboardHistoryOn, state != .unavailable, clipboardPanelAllowed, !secureInputActive(),
              composer.voice == .off
        else { return nil }
        if composer.codeWord == nil, composer.takesPasteAnywhere || composer.takesFollowUpPaste { return state == .notAllowed ? nil : true }
        return composesBesidesCodeWord ? nil : false
    }

    func clipboardBeforeKey(_ event: KeyEvent, _ context: FieldContext) -> Bool? {
        if clipboard.putOnFound {
            if event.printableText != nil {
                clipboardTookKey()
                emit(.rowsTookKey)
                clipboard.held.append((event, context))
                return true
            }
            clipboardFoundNow()
        }
        if clipboard.shown { return clipboardKey(event) }
        if clipboard.reading != nil {
            let command = clipboard.reading?.command ?? false
            clipboard.reading = nil
            if isPasteAnywhere(event) {
                clipboardTookKey()
                return clipboardPasteAgain(command: command)
            }
        }
        guard isPasteAnywhere(event), let command = clipboardOpensIn() else { return nil }
        clipboardTookKey()
        autocompleteLeft(.ignored)
        if !command {
            if let word = composer.codeWord {
                perform(composer.endCodeWord())
                lastTyped.typedIn(word, at: ProcessInfo.processInfo.systemUptime)
            }
            suggestionsBoundary()
            suggestionsUpdate()
            emit(.rowsTookKey)
        }
        clipboard.reads += 1
        clipboard.reading = (-clipboard.reads, command)
        emit(.readClipboard(id: -clipboard.reads))
        return true
    }

    func clipboardRead(_ content: ClipboardContent, id: Int) {
        guard let reading = clipboard.reading, reading.id == id else { return }
        clipboard.reading = nil
        guard clipboardOpensIn() == reading.command else { return }
        let rows = clipboardRows(content)
        guard !rows.isEmpty else { return say(composer.messages.nothingToPaste) }
        clipboardForget()
        clipboard = ClipboardHistoryField(reads: clipboard.reads, rows: rows, all: rows, shown: true, command: reading.command,
                                          first: services.clipboardHistory.firstShowing(),
                                          passesPasteKey: rows.contains(where: \.isImage) && services.clipboardHistory.canPassPasteKey())
        if clipboardFilters, !ClipboardFilter.filtersAtOnce(rows) {
            clipboard.index = ClipboardFilter.Index(rows, language: UIText.language)
        }
        log.notice("clipboard history: shown (\(rows.count) rows\(reading.command ? ", in a command" : ""))")
        emit(.panel(clipboardPanel()))
    }

    func clipboardRows(_ content: ClipboardContent) -> [ClipboardHistoryField.Row] {
        let history = services.clipboardHistory
        let items = Array(history.items().prefix(services.loadSettings().clipboardHistoryKept))
        var rows: [ClipboardHistoryField.Row] = []
        var current: String?
        switch content {
        case .image:
            if !(items.first?.image != nil && history.clipboardIsNewest()) { rows.append(.image) }
        case let .text(text):
            if text.utf16.count <= ClipboardHistoryItem.maxLength * 4, text.count <= ClipboardHistoryItem.maxLength,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, items.first?.text != text {
                rows.append(.text(text, copiedAt: nil))
                current = text
            }
        case .none:
            break
        }
        rows += items.filter { $0.image != nil || $0.text != current }.map { item in
            item.image.map { .keptImage($0, copiedAt: item.copiedAt) } ?? .text(item.text, copiedAt: item.copiedAt)
        }
        if history.state() == .notAllowed { rows.append(.permission) }
        return rows
    }

    public var clipboardShown: Bool { clipboard.shown }

    func clipboardTookKey() {
        shiftHold.keyDown()
        suggesting.shift += 1
        holdHintEnds()
    }

    func clipboardKey(_ event: KeyEvent) -> Bool? {
        if isPasteAnywhere(event) {
            clipboardTookKey()
            let command = clipboard.command
            clipboardHide()
            return clipboardPasteAgain(command: command)
        }
        let modifiers = event.modifiers.subtracting(.capsLock).subtracting(.sides)
        let arrow = event.key == .arrow(.down) || event.key == .arrow(.up)
        if arrow, modifiers.isEmpty || modifiers == [.shift] {
            clipboardTookKey()
            if !clipboard.command { emit(.rowsTookKey) }
            let (down, count) = (event.key == .arrow(.down), clipboard.rows.count)
            guard count > 0 else { return true }
            if modifiers == [.shift] {
                if clipboard.anchor == nil { clipboard.anchor = clipboard.chosen }
                clipboard.chosen = min(max(clipboard.chosen + (down ? 1 : -1), 0), count - 1)
            } else {
                clipboard.anchor = nil
                clipboard.chosen = (clipboard.chosen + (down ? 1 : -1) + count) % count
            }
            clipboardReveal()
            emit(.panel(clipboardPanel()))
            return true
        }
        if modifiers.isEmpty, let taken = clipboardSideArrow(event) { return taken }
        if let taken = clipboardFilterKey(event, modifiers: modifiers) { return taken }
        guard modifiers.isEmpty else {
            let deletes = event.key == .forwardDelete && modifiers == .control && composer.engineState.isComposing
            if deletes { clipboardTookKey() }
            clipboardHide()
            return deletes ? true : nil
        }
        switch event.key {
        case .enter, .keypadEnter, .tab:
            clipboardTookKey()
            if clipboard.found != clipboard.filter {
                clipboard.putOnFound = true
                if !clipboard.command { emit(.rowsTookKey) }
                return true
            }
            guard !clipboard.rows.isEmpty else {
                if !clipboard.command { emit(.rowsTookKey) }
                return true
            }
            clipboardPut(clipboardSelection(), key: event)
            return true
        case .arrow(.right), .escape:
            clipboardTookKey()
            if !clipboard.command { emit(.rowsTookKey) }
            clipboardHide()
            return true
        default:
            clipboardHide()
            return nil
        }
    }

    var clipboardFilters: Bool { !clipboard.command }

    private func clipboardFilterKey(_ event: KeyEvent, modifiers: Modifiers) -> Bool? {
        guard clipboardFilters, modifiers.isSubset(of: .shift) else { return nil }
        switch event.key {
        case .backspace where modifiers.isEmpty && !clipboard.filter.isEmpty:
            clipboard.filter.removeLast()
        case .space where !clipboard.filter.isEmpty:
            clipboard.filter += " "
        case .character:
            guard let text = event.printableText, text.count == 1, !text.contains(where: \.isWhitespace) else { return nil }
            clipboard.filter += text
        default:
            return nil
        }
        clipboardTookKey()
        emit(.rowsTookKey)
        clipboardFiltered()
        emit(.panel(clipboardPanel()))
        return true
    }

    private func clipboardFiltered() {
        tasks.cancel(.clipboardFilter)
        let filter = clipboard.filter
        if filter.isEmpty { return clipboardKeeps(clipboard.all, filter) }
        if let index = clipboard.index {
            tasks.start(.clipboardFilter) { post in
                if let rows = await index.rows(filter) { post(.clipboardFiltered(rows, filter: filter)) }
            }
            return
        }
        if clipboard.keys == nil {
            let language = UIText.language
            clipboard.keys = clipboard.all.map { ClipboardFilter.key($0, language: language) }
        }
        let keys = clipboard.keys ?? []
        clipboardKeeps(zip(clipboard.all, keys).compactMap { row, key in
            key.map { ClipboardFilter.matches($0, filter) } == true ? row : nil
        }, filter)
    }

    func clipboardFound(_ found: [Int], filter: String) {
        guard clipboard.shown, filter == clipboard.filter else { return }
        let (put, held) = (clipboard.putOnFound, clipboard.held)
        clipboard.held = []
        clipboardKeeps(found.compactMap { clipboard.all.indices.contains($0) ? clipboard.all[$0] : nil }, filter)
        if put, !clipboard.rows.isEmpty {
            clipboardPut(clipboardSelection(), key: nil)
        } else {
            emit(.panel(clipboardPanel()))
        }
        clipboardHandOn(held)
    }

    private func clipboardFoundNow() {
        let filter = clipboard.filter
        guard let found = clipboard.index.map({ $0.rowsNow(filter) }) ?? [] else { return clipboardNotFoundInTime() }
        tasks.cancel(.clipboardFilter)
        clipboardFound(found, filter: filter)
    }

    private func clipboardNotFoundInTime() {
        log.notice("clipboard history: ⏎'s rows not found in time, nothing put in")
        clipboard.putOnFound = false
        let held = clipboard.held
        clipboard.held = []
        clipboardHandOn(held)
    }

    private func clipboardHandOn(_ held: [(event: KeyEvent, context: FieldContext)]) {
        guard !held.isEmpty else { return }
        log.notice("clipboard history: \(held.count) keys typed after ⏎ handed on")
        for (event, context) in held {
            let told = FieldContext(read: context.read.intersection([.secure]), field: context.field, secure: context.secure)
            if !keyHandedOn(event, told), let text = event.printableText { emit(.commit(text)) }
        }
    }

    private func clipboardKeeps(_ rows: [ClipboardHistoryField.Row], _ filter: String) {
        (clipboard.rows, clipboard.found, clipboard.putOnFound) = (rows, filter, false)
        (clipboard.chosen, clipboard.anchor, clipboard.top) = (0, nil, 0)
        log.notice("clipboard history: filtered (\(filter.count) characters, \(rows.count) of \(clipboard.all.count) rows)")
    }

    func clipboardPasteAgain(command: Bool) -> Bool? {
        if command {
            log.notice("clipboard history: ⌃V again, as it is")
            return nil
        }
        guard services.clipboardHistory.canPassPasteKey() else {
            log.notice("clipboard history: ⌃V again, as it is")
            return false
        }
        log.notice("clipboard history: ⌃V again, the app's own paste")
        emit(.rowsTookKey)
        passPasteKeyToApp()
        return true
    }

    func clipboardPick(_ index: Int) -> Bool {
        guard clipboard.shown, index >= 0, clipboard.rows.indices.contains(clipboard.top + index) else { return false }
        guard clipboard.found == clipboard.filter else { return true }
        clipboardPut([clipboard.top + index], key: nil)
        return true
    }

    func clipboardScroll(_ steps: Int) -> Bool {
        guard clipboard.shown else { return false }
        guard !clipboard.rows.isEmpty else { return true }
        let target = min(max(clipboard.chosen.saturatingAdding(steps), 0), clipboard.rows.count - 1)
        guard steps != 0, target != clipboard.chosen || clipboard.anchor != nil else { return true }
        (clipboard.chosen, clipboard.anchor) = (target, nil)
        clipboardReveal()
        emit(.panel(clipboardPanel()))
        return true
    }

    private func clipboardReveal() {
        clipboard.top = ListPage.first(top: clipboard.top, chosen: clipboard.chosen, count: clipboard.rows.count)
    }

    func clipboardSelection() -> [Int] {
        guard let anchor = clipboard.anchor, anchor != clipboard.chosen else { return [clipboard.chosen] }
        return Array(min(anchor, clipboard.chosen)...max(anchor, clipboard.chosen))
    }

    func clipboardHide() {
        let shown = clipboard.shown
        clipboardForget()
        if shown { emit(.panel(composer.wantsPanel ? panelModel() : nil)) }
    }

    func clipboardForget() {
        tasks.cancel(.clipboardFilter)
        clipboard.index?.stop()
        clipboard = ClipboardHistoryField(reads: clipboard.reads)
    }

    func clipboardLeft() {
        clipboardHide()
    }

    func clipboardPut(_ picked: [Int], key: KeyEvent?) {
        let (rows, command) = (clipboard.rows, clipboard.command)
        let texts = picked.reversed().compactMap { index -> String? in
            guard rows.indices.contains(index), case let .text(text, _) = rows[index] else { return nil }
            return text
        }
        guard !texts.isEmpty else {
            let index = picked.count == 1 ? picked[0] : clipboard.chosen
            let row = rows.indices.contains(index) ? rows[index] : nil
            if key != nil, !command { emit(.rowsTookKey) }
            clipboardForget()
            switch row {
            case let .keptImage(image, _)? where command:
                log.notice("clipboard history: a kept image, into a command")
                clipboardKeptImage(image.id)
            case let .keptImage(image, _)?:
                emit(.panel(nil))
                log.notice("clipboard history: a kept image pasted (\(image.bytes) bytes)")
                countClipboardPaste()
                emit(.platform(.pasteImage(id: image.id)))
            case .image? where command:
                log.notice("clipboard history: the image, as ⌃V in a command")
                countClipboardPaste()
                perform(composer.pasteAnywhere(nil) ?? [.showPanel])
            case .image?:
                emit(.panel(nil))
                if services.clipboardHistory.canPassPasteKey() {
                    log.notice("clipboard history: the image, ⌃V given to the app")
                    countClipboardPaste()
                    passPasteKeyToApp()
                }
            case .permission?:
                emit(.panel(composer.wantsPanel ? panelModel() : nil))
                services.clipboardHistory.openPermission()
            case .text?, nil:
                emit(.panel(composer.wantsPanel ? panelModel() : nil))
            }
            return
        }
        let text = texts.count == 1 ? texts[0] : texts.map(Self.withoutEndingLineBreaks).joined(separator: "\n")
        clipboardForget()
        log.notice("clipboard history: \(texts.count) put in (\(text.count) characters\(command ? ", into a command" : ""))")
        countClipboardPaste()
        if command {
            perform(composer.pasteAnywhere(.text(text)) ?? [.showPanel])
            return
        }
        let put = intoField(text)
        if key != nil { emit(.rowByKey) }
        emit(.commit(put))
        lastTypedPutIn(put, byKey: key != nil)
        suggestionsBoundary()
        emit(.panel(nil))
    }

    private func clipboardKeptImage(_ id: String) {
        guard let file = services.clipboardHistory.imageFile(id) else { return clipboardNothingToPaste() }
        clipboard.reads += 1
        let read = -clipboard.reads
        clipboard.reading = (read, true)
        tasks.start(nil) { post in post(.clipboardKeptImage(try? Data(contentsOf: file), read: read)) }
    }

    func clipboardKeptImageRead(_ data: Data?, read: Int) {
        guard let reading = clipboard.reading, reading.id == read else { return }
        clipboard.reading = nil
        guard clipboardOpensIn() == true else { return emit(.panel(composer.wantsPanel ? panelModel() : nil)) }
        guard let data else { return clipboardNothingToPaste() }
        countClipboardPaste()
        perform(composer.pasteAnywhere(.image(data)) ?? [.showPanel])
    }

    private func clipboardNothingToPaste() {
        emit(.panel(composer.wantsPanel ? panelModel() : nil))
        say(composer.messages.nothingToPaste)
    }

    static func withoutEndingLineBreaks(_ text: String) -> String {
        var text = Substring(text)
        while text.last?.isNewline == true { text.removeLast() }
        return String(text)
    }

    func clipboardPanel() -> PanelModel? {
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
        let rows = window.map { index in
            let row = clipboard.rows[index]
            let (text, comment) = Self.clipboardRowText(row, now: now, passesPasteKey: passes, in: t)
            return PanelModel.Row(label: selected.contains(index) ? "✓" : "", text: text, comment: comment, kind: .candidate,
                                  icon: Self.clipboardRowIcon(row), pickable: row != .permission, choice: index, fullText: row.fullText)
        }
        let footer = clipboardFooter(rows: all, selecting: !selected.isEmpty, in: t)
        var detail = t.tr("剪贴板", "Clipboard")
        if !selected.isEmpty { detail += t.tr(" · 已选 \(selected.count) 条", " · \(selected.count) selected") }
        if filtered, clipboard.found == clipboard.filter {
            detail += all == 0 ? t.tr(" · 没有匹配", " · no match")
                : all == 1 ? t.tr(" · 1 条匹配", " · 1 match") : t.tr(" · \(all) 条匹配", " · \(all) matches")
        }
        if let position = ListPage.position(window, count: all) { detail += " · " + position }
        let highlighted = window.contains(clipboard.chosen) ? clipboard.chosen - window.lowerBound : nil
        let input = filtered ? PanelModel.Input(prompt: t.tr("筛选 › ", "filter › "), text: clipboard.filter, caret: clipboard.filter.count) : nil
        return keyHinted(PanelModel(rows: rows, highlighted: highlighted, input: input, footer: footer, detail: notice ?? detail))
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

    static func clipboardRowText(_ row: ClipboardHistoryField.Row, now: Date, passesPasteKey: Bool,
                                 in t: InterfaceWords) -> (text: String, comment: String) {
        let terms = Platform.current.terms
        switch row {
        case let .keptImage(image, copiedAt):
            let when = RelativeTime.ago(copiedAt, now: now, language: t.language, style: .short)
            let comment = byteSize(image.bytes, language: t.language) + " · " + when
            return (t.tr("图片 \(image.width) × \(image.height)", "Image \(image.width) × \(image.height)"),
                    passesPasteKey ? comment : comment + t.tr(" · \(terms.enter) 放到剪贴板", " · \(terms.enter) puts it on the clipboard"))
        case .image:
            return (t.tr("剪贴板里的图片", "Image on the clipboard"),
                    passesPasteKey ? "" : t.tr("已在剪贴板上", "on the clipboard already"))
        case .permission:
            return (t.tr("要记下历史，请允许「从其他App粘贴」", "To keep a history, allow Paste from Other Apps"),
                    t.tr("\(terms.enter) 打开「隐私与安全性」", "\(terms.enter) opens Privacy & Security"))
        case let .text(text, copiedAt):
            let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            let first = String(lines.first ?? "").map { $0.isWhitespace || $0.unicodeScalars.contains { $0.properties.generalCategory == .control } ? " " : String($0) }
                .joined().trimmingCharacters(in: .whitespaces)
            let shown = first.count > clipboardRowLength ? String(first.prefix(clipboardRowLength)) + "…" : first
            let more = lines.count - 1
            let size = more == 1 ? t.tr("+1 行", "+1 line") : more > 1 ? t.tr("+\(more) 行", "+\(more) lines")
                : text.count == 1 ? t.tr("1 字", "1 char") : t.tr("\(text.count) 字", "\(text.count) chars")
            let when = copiedAt.map { RelativeTime.ago($0, now: now, language: t.language, style: .short) }
                ?? t.tr("剪贴板里的", "on the clipboard")
            return (shown, size + " · " + when)
        }
    }
}
