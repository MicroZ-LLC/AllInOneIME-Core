import Foundation

extension Composer {
    public struct Selection: Equatable, Sendable {
        public var text: String
        public var range: Range<Int>?

        public init(text: String, range: Range<Int>? = nil) {
            self.text = text
            self.range = range
        }
    }

    enum ParkedForSelection: Equatable {
        case key(KeyEvent)
        case actionKeyTap
        case row(OneAt.Action)
        case settings
    }

    enum SelectionReadKey {
        case edits
        case parks
        case settles
    }

    func parkForSelection(_ parked: ParkedForSelection) {
        shiftPressedAt = nil
        optionPressed = nil
        voiceKeys.keyPressed()
        if let before = parkedForSelection, before != .settings {
            guard case let .key(event) = parked, event.key == .escape else { return }
        }
        let row: OneAt.Action?, chosen: Bool
        if case let .row(clicked) = parked {
            (row, chosen) = (clicked, true)
        } else {
            (row, chosen) = (rowOfTheKey(), oneAtHighlightMoved)
        }
        selectionReading.park(.init(what: parked, row: row, isRowChosen: chosen, runs: oneAtList.runsNow))
    }

    private func rowOfTheKey() -> OneAt.Action? {
        let rows = oneAt == nil ? questionAskRows : oneAtRows
        guard let place = oneAt == nil ? questionAskHighlighted : oneAtHighlighted, rows.indices.contains(place) else { return nil }
        return keyedRow(rows[place]) ?? (rows[place] == .askFront ? .write(.question) : rows[place])
    }

    func whileSelectionIsRead(_ event: KeyEvent) -> SelectionReadKey? {
        guard selectionPending, draft.hasPrefix(commandTrigger), !isIdleMagicChord(event) else { return nil }
        let key = returnForCommandDraft(event)
        let kind = oneAt != nil ? readKind(of: key) : commandReadKind(of: key)
        return parkedForSelection == nil || parkedCanBeTakenBack || kind == .parks ? kind : .settles
    }

    private func readKind(of event: KeyEvent) -> SelectionReadKey {
        let modifiers = event.modifiers.subtracting(.capsLock), lone = draft == commandTrigger && !engineState.isComposing
        if placesPick(event) || oneAtLeavesToTyping(event) { return .edits }
        let listsKey: Bool
        switch event.key {
        case .enter, .keypadEnter: listsKey = modifiers.isEmpty || modifiers == [.shift]
        case .escape: listsKey = modifiers.isEmpty
        case .tab: listsKey = modifiers.subtracting(.shift).isEmpty && (!lone || !oneAtRows.isEmpty)
        case .arrow(.up), .arrow(.down): listsKey = modifiers.isEmpty
        default: listsKey = false
        }
        if typedTextIsEnough, parkedKeyDoesRow(event) { return .settles }
        if isActionKey(event) { return .parks }
        switch event.key {
        case .backspace, .arrow(.up), .arrow(.down):
            return modifiers.isEmpty ? .edits : .settles
        case .enter, .keypadEnter, .escape, .tab:
            return listsKey ? .parks : .settles
        default:
            guard let text = plainText(of: event), !lone || event.isDeadKey || text.allSatisfy(startsSentence) else { return .settles }
            return .edits
        }
    }

    private func commandReadKind(of event: KeyEvent) -> SelectionReadKey {
        guard commandTakesSelection else { return .settles }
        if placesPick(event) && questionRowsByPlace > 0 || worksInSecondList(event) || putsLetters(event) { return .edits }
        if isActionKey(event) || spaceStarts(event) { return typedTextIsEnough ? .settles : .parks }
        let bare = event.modifiers.subtracting(.capsLock).isEmpty
        switch event.key {
        case .enter, .keypadEnter: return bare && !typedTextIsEnough ? .parks : .settles
        case .backspace: return bare ? .edits : .settles
        default: return plainText(of: event) == nil ? .settles : .edits
        }
    }

    private func worksInSecondList(_ event: KeyEvent) -> Bool {
        guard oneAt == nil, let query = paletteQuery else { return false }
        let plain = event.modifiers.subtracting([.capsLock, .shift]).isEmpty
        switch event.key {
        case .enter, .keypadEnter, .tab, .escape, .arrow(.up), .arrow(.down): return plain
        case .space where plain: return !query.isEmpty
        default: return isActionKey(event)
        }
    }

    private func plainText(of event: KeyEvent) -> String? {
        guard event.modifiers.subtracting([.capsLock, .shift, .option]).isEmpty else { return nil }
        return event.composed ?? event.printableText
    }

    var typedTextIsEnough: Bool {
        if oneAt != nil {
            let rows = oneAtRows
            guard rows.indices.contains(oneAtHighlighted), case .value = rows[oneAtHighlighted] else { return false }
            return true
        }
        guard let kind = draftCommand?.kind, [.note, .link, .run].contains(kind) else { return false }
        return !sentText.isEmpty || !composedText.isEmpty
    }

    private func spaceStarts(_ event: KeyEvent) -> Bool {
        actionKey == .space && event.key == .space && event.modifiers.subtracting([.capsLock, .shift]).isEmpty
            && !engineState.isComposing && (!engineState.isAsciiMode || beforeCursor.hasSuffix(" "))
    }

    private var commandTakesSelection: Bool {
        guard !isLevelTwo, voice == .off, let command = draftCommand, command != .reply else { return false }
        return Self.usesSelection(command)
    }

    public var readsSelection: Bool { selectionPending && (oneAt != nil || commandTakesSelection) }

    func rangeToldAgain(_ range: Range<Int>?) {
        guard !selectionPending, selectionInTheWay, range?.isEmpty == true else { return }
        selectionReading.selectionIsGone()
    }

    public func settleSelectionRead(before event: KeyEvent) -> [Effect] {
        guard whileSelectionIsRead(event) == .settles else { return [] }
        return giveUpSelectionRead()
    }

    func giveUpSelectionRead() -> [Effect] {
        takeBackParkedKey()
        return endSelectionRead()
    }

    func endSelectionRead() -> [Effect] {
        guard selectionPending else { return [] }
        selectionReading.giveUp()
        return doneReading(nil)
    }

    private var parkedCanBeTakenBack: Bool {
        switch parkedForSelection {
        case nil: return false
        case .settings?: return true
        case .key? where oneAt == nil, .actionKeyTap? where oneAt == nil: return true
        case let .key(event)? where !parkedKeyDoesRow(event): return false
        default: break
        }
        switch selectionReading.parked?.row {
        case .command?, .write?, .edit?, .askFront?, .lastResult?: return true
        case .chinese?, .reselect?, .value?, .open?, .reminder?, .insert?, nil: return false
        }
    }

    func takeBackParkedKey() {
        guard parkedCanBeTakenBack else { return }
        _ = selectionReading.takeParked()
    }

    func typesOnBehindParkedKey(before event: KeyEvent) -> [Effect] {
        guard case let .command(command)? = selectionReading.parked?.row, parkedCompletes, !placesPick(event) else {
            takeBackParkedKey()
            return []
        }
        _ = selectionReading.takeParked()
        return doOneAt(.command(command), run: false)
    }

    private var parkedCompletes: Bool {
        switch parkedForSelection {
        case .row?: return true
        case let .key(event)?: return event.key == .tab
        case .actionKeyTap?, .settings?, nil: return false
        }
    }

    func chooseEndingTheRead(_ index: Int) -> [Effect] {
        let asks = questionAskRows.count, settled = giveUpSelectionRead()
        return settled + chooseRow(index + questionAskRows.count - asks)
    }

    func leaveSelectionUnread() {
        guard selectionPending, parkedForSelection == nil else { return }
        selectionReading.giveUp()
    }

    func selectionReadOnLeaving() -> [Effect] {
        selectionReading.supposeRange()
        guard parkedForSelection != nil else { return [] }
        return giveUpSelectionRead()
    }

    public func selectionRead(_ selected: Selection?) -> [Effect] {
        guard selectionPending else { return [] }
        selectionReading.end(found: selected != nil)
        return doneReading(selected)
    }

    private func doneReading(_ selected: Selection?) -> [Effect] {
        let parked = selectionReading.takeParked(), row = parked?.row, chosen = parked?.isRowChosen ?? false
        guard !isLevelTwo, draft.hasPrefix(commandTrigger) else { return [] }
        if let selected, Selection.isNone(selected.text) {
            selectionReading.nothingIsSelected()
        } else if let selected {
            dropFrontForSelection()
            selectionReading.take(selected)
            oneAtCache = nil
        }
        let effects = forField([.updateMarkedText, .showPanel])
        switch parked?.what {
        case let .key(event)?:
            return effects
                + doParked(on: row, chosen: chosen, doesRow: parkedKeyDoesRow(event), run: event.key != .tab) {
                    replayParked(event, runs: parked?.runs ?? false)
                }
        case .actionKeyTap?:
            return effects + doParked(on: row, chosen: chosen, doesRow: true) { forField(actionKeyPressed() ?? []) }
        case let .row(action)?:
            guard oneAt != nil else { return effects }
            return effects + doParked(on: action, chosen: true, doesRow: true) { forField(doOneAt(action, run: true)) }
        case .settings?:
            return effects + forField(openSettings())
        case nil:
            return effects
        }
    }

    private func doParked(on row: OneAt.Action?, chosen: Bool, doesRow: Bool, run: Bool = true, _ done: () -> [Effect]) -> [Effect] {
        if selection != nil {
            replyState.ahead.shown = nil
        } else if let row {
            replyState.ahead.shown = ShownRows(rows: [row], highlighted: 0)
        }
        guard oneAt != nil, doesRow else { return done() }
        if selection != nil {
            guard chosen, let row else { return landsOnReselect ? [.showPanel] : done() }
            let ofSelection = row == .askFront ? .write(.question) : row
            oneAtHighlight = oneAtRows.firstIndex(of: ofSelection) ?? oneAtHighlighted
            return forField(doOneAt(ofSelection, run: run))
        }
        guard let row, let listed = oneAtRows.firstIndex(of: row) else {
            return row == .askFront ? [.showPanel] : forField(finishOneAsTyped())
        }
        oneAtHighlight = listed
        return done()
    }

    private var landsOnReselect: Bool {
        let rows = oneAtRows
        guard rows.indices.contains(oneAtHighlighted), case .reselect = rows[oneAtHighlighted] else { return false }
        return true
    }

    private func parkedKeyDoesRow(_ event: KeyEvent) -> Bool {
        let modifiers = event.modifiers.subtracting(.capsLock)
        if event.key == .tab { return modifiers.subtracting(.shift).isEmpty }
        let enter = (event.key == .enter || event.key == .keypadEnter) && modifiers.isEmpty
        return enter || isActionKey(event)
    }
}

extension Composer.Selection {
    public static func isNone(_ text: String) -> Bool {
        text.allSatisfy { $0.isWhitespace || Composer.zeroWidthFillers.contains($0) }
    }
}
