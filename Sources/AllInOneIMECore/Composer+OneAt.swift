import Foundation

extension Composer {
    public static let oneAtRowsShown = 7

    public var oneAt: (text: String, letters: String?)? {
        guard !isLevelTwo, voice == .off, draft.hasPrefix(commandTrigger), !draftHasCommand else { return nil }
        let after = draft.dropFirst(commandTrigger.count)
        guard engineState.isComposing, let engine else {
            let name = after.first?.isLetter == true && after.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
            return (String(after), name ? String(after) : nil)
        }
        let state = engineState
        let picked = PinyinLine.Whole(state.preedit).picked
        let candidate = state.candidates.indices.contains(state.highlighted) ? picked + state.candidates[state.highlighted].text
            : picked.isEmpty ? engine.rawInput : state.preedit
        let at = after.count - cursorTailCount
        let text = String(after.prefix(at)) + candidate + String(after.dropFirst(at))
        let letters = after.isEmpty && picked.isEmpty ? engine.rawInput.filter { $0.isASCII && ($0.isLetter || $0.isNumber) } : nil
        if typesZhuyin, letters?.count != engine.rawInput.count || engine.rawInput.first?.isLetter != true { return (text, nil) }
        return (text, letters?.isEmpty == false ? letters : nil)
    }

    public var oneAtRows: [OneAt.Action] {
        guard let (text, letters) = oneAt else { return [] }
        let app = appInUse(), noAI = !aiAllowed() || secureInputActive(), front = offersAhead
        let fileQuery = oneAtFileQuery
        if fileQuery != nil, oneAtFiles.query != fileQuery { showOneAtFiles() }
        let files = fileQuery != nil && oneAtFiles.query == fileQuery ? oneAtFiles.rows : []
        let key = OneAtKey(text: text, letters: letters, selection: selection?.text, generation: commandsGeneration, usage: commandUsage,
                           app: app, noAI: noAI, files: files.map(\.path), main: inputLanguages.first ?? .chinese,
                           language: messages.language, screenshot: attachmentPutsAskFirst, front: front,
                           pointed: front && aheadPointed)
        if let cached = oneAtCache, cached.key == key { return cached.rows }
        let named = letters.map { matches(for: $0) } ?? (text.isEmpty && selection == nil ? matches(for: "") : [])
        var input = OneAt.Input(text: text, letters: letters, selection: selection.flatMap { selectionFits ? $0.text : nil },
                                commands: commands, named: named, usage: commandUsage, app: app,
                                chat: AppClass(app: app) == .chat, noAI: noAI, mainLanguage: key.main,
                                instant: instantResults, files: files, reminder: { [parseReminder] in parseReminder($0) },
                                words: commandWords())
        (input.front, input.pointed) = (key.front, key.pointed)
        var rows = screenshotFirst(OneAt.actions(input))
        if rows.isEmpty, selection != nil, text.isEmpty {
            rows = Command.palette("", in: commands, usage: commandUsage, app: app, limit: .max).filter { !$0.usesAI }.map(OneAt.Action.command)
        }
        let before = oneAtCache?.key
        if before?.text != key.text || before?.letters != key.letters || before?.selection != key.selection {
            oneAtReset()
        } else if oneAtHighlightMoved, let id = oneAtHighlightedID,
                  let index = rows.firstIndex(where: { $0.id == id })
                      ?? (id == OneAt.Action.askFront.id ? rows.firstIndex(of: .write(.question)) : nil) {
            oneAtHighlight = index
        } else {
            oneAtHighlight = 0
            oneAtHighlightMoved = false
        }
        oneAtCache = (key, rows)
        return rows
    }

    struct OneAtKey: Equatable {
        var text: String
        var letters: String?
        var selection: String?
        var generation: Int
        var usage: CommandUsage
        var app: String?
        var noAI: Bool
        var files: [String]
        var main: Language
        var language: String
        var screenshot = false
        var front = false
        var pointed = false
    }

    private func commandWords() -> (Command) -> [String] {
        if oneAtWords.generation != commandsGeneration {
            var words: [String: [String]] = [:]
            for command in commands where command.custom != nil || command.plugin != nil || command.script != nil {
                words[command.name] = Self.words(of: command).flatMap(OneAt.words)
            }
            oneAtWords = (commandsGeneration, words)
        }
        let words = oneAtWords.words
        return { words[$0.name] ?? [] }
    }

    static func words(of command: Command) -> [String] {
        var words: [String] = []
        if let summary = command.custom?.summary { words.append(summary) }
        if let summary = command.plugin?.manifest.summary { words += [summary.en] + (summary.zh.map { [$0] } ?? []) }
        if let script = command.script { words += [script.title] + script.searchTerms }
        return words
    }

    public var oneAtHighlighted: Int {
        let count = oneAtRows.count
        return count == 0 ? 0 : min(oneAtHighlight, count - 1)
    }

    public var oneAtFirstVisible: Int {
        let count = oneAtRows.count, highlight = oneAtHighlighted, shown = Self.oneAtRowsShown
        var top = min(oneAtTop, max(count - shown, 0))
        if highlight < top { top = highlight } else if highlight >= top + shown { top = highlight - shown + 1 }
        return max(top, 0)
    }

    public var oneAtVisible: ArraySlice<OneAt.Action> {
        let rows = oneAtRows, first = oneAtFirstVisible
        return rows[first..<min(first + Self.oneAtRowsShown, rows.count)]
    }

    func oneAtReset() {
        oneAtHighlight = 0
        oneAtTop = 0
        oneAtHighlightMoved = false
        oneAtHighlightedID = nil
    }

    func moveOneAtHighlight(by steps: Int, wraps: Bool = true) {
        let rows = oneAtRows, count = rows.count
        guard count > 0 else { return }
        let current = oneAtHighlighted
        oneAtHighlight = wraps ? (current + steps % count + count) % count : min(max(current.saturatingAdding(steps), 0), count - 1)
        oneAtTop = oneAtFirstVisible
        oneAtHighlightMoved = true
        oneAtHighlightedID = rows[oneAtHighlight].id
        replyState.ahead.picked = nil
    }

    func handleOneAtKey(_ event: KeyEvent, composing: Bool) -> Response? {
        guard oneAt != nil else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock)
        let plain = modifiers.subtracting(.shift).isEmpty
        let lone = draft == commandTrigger && !composing
        switch event.key {
        case .enter, .keypadEnter:
            if modifiers == [.shift] { return .consumed(finishOneAsTyped()) }
            guard modifiers.isEmpty else { return nil }
            if oneAtRows.isEmpty, selection == nil { return .consumed(finishOneAsTyped()) }
            return .consumed(doHighlightedOneAt(run: true))
        case .tab where plain:
            guard !oneAtRows.isEmpty else { return lone ? commitPalette(then: event) : .consumed() }
            return .consumed(doHighlightedOneAt(run: false))
        case .arrow(.up), .arrow(.down):
            guard plain else { return nil }
            moveOneAtHighlight(by: event.key == .arrow(.up) ? -1 : 1)
            return .consumed([.showPanel])
        case .escape:
            if selection != nil { return .consumed(finish(committing: "", selection: .kept)) }
            if oneAtStatsHighlighted { return .consumed(finish(committing: "")) }
            guard lone else { return .consumed(finishOneAsTyped()) }
            draft = ""
            setLevelOnePhase()
            return .consumed([.updateMarkedText, .hidePanel])
        case .arrow(.right) where !composing && plain && cursorTailCount == 0:
            if selection != nil { return Response(effects: finish(committing: "", selection: .kept), handled: false) }
            return commitPalette(then: event)
        case .space where composing && plain:
            guard let letters = oneAt?.letters?.lowercased(), let command = commands.first(where: { $0.name == letters }) else { return nil }
            return .consumed(doOneAt(.command(command), run: false))
        default:
            break
        }
        if composing, draft == commandTrigger, plain, let engine, let text = event.printableText, text.count == 1,
           let c = text.first, c.isASCII, c.isNumber, case let name = engine.rawInput.lowercased() + text,
           name.first?.isLetter == true, commands.contains(where: { $0.name.hasPrefix(name) }),
           PinyinLine.Whole(engineState.preedit).picked.isEmpty {
            let letters = engine.rawInput
            engine.clearComposition()
            engineState = engine.snapshot()
            draft += letters + text
            setLevelOnePhase()
            return .consumed([.updateMarkedText, .showPanel])
        }
        guard lone else { return nil }
        if [Key.arrow(.left), .home, .end, .pageUp, .pageDown, .forwardDelete].contains(event.key)
            || !modifiers.isDisjoint(with: [.control, .command]) { return commitPalette(then: event) }
        if event.key == .space { return plain ? commitPalette(then: event) : nil }
        guard plain, let text = event.printableText, let c = text.first, text.count == 1 else { return nil }
        if c.isLetter || c.isNumber || c == "(" || !c.isASCII || typesZhuyin && PinyinScheme.zhuyinInitials.contains(c) { return nil }
        return commitPalette(then: event)
    }

    public var oneAtStatsHighlighted: Bool {
        guard oneAt != nil else { return false }
        let rows = oneAtRows
        return rows.indices.contains(oneAtHighlighted) && rows[oneAtHighlighted] == .command(.stats)
    }

    func copyWeekStats() -> [Effect] {
        finish(committing: "") + [.copyWeekStatsImage, used(.stats)]
    }

    func oneAtActionKey() -> [Effect]? {
        guard oneAt != nil else { return nil }
        if oneAtRows.isEmpty, selection == nil { return finishOneAsTyped() }
        return doHighlightedOneAt(run: true)
    }

    var oneAtVoiceCommand: Command {
        let rows = oneAtRows
        if rows.indices.contains(oneAtHighlighted), case let .command(command) = rows[oneAtHighlighted] { return command }
        return paletteMatches[paletteHighlighted]
    }

    func chooseOneAt(_ index: Int) -> [Effect] {
        let row = oneAtFirstVisible + index, rows = oneAtRows
        guard rows.indices.contains(row) else { return [] }
        guard selectionPending else {
            guard let action = clickedRow(rows[row], at: index) else { return [.showPanel] }
            oneAtHighlight = rows.firstIndex(of: action) ?? row
            return doOneAt(action, run: true)
        }
        if parkedForSelection == nil {
            parkForSelection(.row(rows[row]))
            return []
        }
        let settled = selectionRead(nil)
        guard oneAt != nil, let listed = oneAtRows.firstIndex(of: rows[row]) else { return settled }
        oneAtHighlight = listed
        return settled + doOneAt(rows[row], run: true)
    }

    func scrollOneAt(by steps: Int) -> [Effect] {
        guard !oneAtRows.isEmpty, steps != 0, parkedForSelection == nil else { return [] }
        moveOneAtHighlight(by: steps, wraps: false)
        return [.showPanel]
    }

    func doHighlightedOneAt(run: Bool) -> [Effect] {
        let rows = oneAtRows
        guard rows.indices.contains(oneAtHighlighted) else { return [] }
        guard let row = keyedRow(rows[oneAtHighlighted]) else { return [.showPanel] }
        return doOneAt(row, run: run)
    }

    public func oneAtClicked(_ row: Int) -> [Effect] {
        guard oneAt != nil else { return questionRowClicked(row) }
        let rows = oneAtRows, index = oneAtFirstVisible + row
        guard rows.indices.contains(index), oneAtUnavailable(rows[index]) != nil else { return [] }
        return doOneAt(rows[index], run: true)
    }

    public func oneAtUnavailable(_ action: OneAt.Action) -> OneAt.Unavailable? {
        if action == .askFront { return aheadUnreadable ? .frontUnreadable : nil }
        guard case let .command(command) = action, command.usesAI else { return nil }
        if secureInputActive() { return .passwordField }
        return aiAllowed() ? nil : .noAI
    }

    func doOneAt(_ action: OneAt.Action, run: Bool) -> [Effect] {
        if action == .askFront { return pickAhead() }
        if run, let unavailable = oneAtUnavailable(action) {
            let notice = unavailable == .noAI ? aiRefusal() : messages.secureInputCommand
            return [.notice(notice ?? unavailable.reason(InterfaceWords(language: messages.language))), .showPanel]
        }
        switch action {
        case let .command(command):
            if engineState.isComposing, let engine {
                engine.clearComposition()
                engineState = engine.snapshot()
            }
            draft = commandTrigger
            cursorTail = ""
            return complete([command], at: 0, run: run) + pasteAttachedScreenshot(for: command)
        case let .value(value):
            return finish(committing: value)
        case let .open(result):
            return finish(committing: "") + [opening(result.path), used(.open)]
        case let .reminder(reminder):
            let text = oneAt?.text.trimmingCharacters(in: .whitespaces) ?? ""
            return finish(committing: "") + [.addReminder(reminder, input: text), used(.reminder)]
        case let .write(command):
            return writeOneAt(command)
        case .edit:
            return editOneAt()
        case .askFront:
            return pickAhead()
        }
    }

    private func editOneAt() -> [Effect] {
        if let improve = Command.preset(.improve, in: commands) { return writeOneAt(improve) }
        var effects: [Effect] = []
        if let engine, engine.snapshot().isComposing { effects += convertComposition(engine) }
        let text = String(draft.dropFirst(commandTrigger.count)).trimmingCharacters(in: .whitespaces)
        guard let selected = selectionInUse, !text.isEmpty else { return effects }
        if let refusal = aiRefusal() { return effects + [.updateMarkedText, .notice(refusal)] }
        (draft, cursorTail) = ("\(commandTrigger)\(Command.edit.name) " + text, "")
        setLevelOnePhase()
        let input = Prompt.editRequest(instruction: "improve: " + text, text: selected)
        let id = beginRequest(.edit)
        refineRequest = .command(.edit, input: input)
        return effects + requestStarted(.startCommand(.edit, input: input, id: id), commands: [], codeLeft: false).effects
    }

    func writeOneAt(_ command: Command) -> [Effect] {
        (replyState.ahead.done, replyState.frontDone) = (true, true)
        var effects: [Effect] = []
        if let engine, engine.snapshot().isComposing { effects += convertComposition(engine) }
        let text = String(draft.dropFirst(commandTrigger.count)).trimmingCharacters(in: .whitespaces)
        draft = "\(commandTrigger)\(command.name) " + text
        cursorTail = ""
        setLevelOnePhase()
        let started = startAction().effects
        return effects + (isLevelTwo || phase == .idle ? started : [.updateMarkedText, .showPanel] + started)
    }

    private func finishOneAsTyped() -> [Effect] {
        var text = typedByUser(draft)
        if let engine, engine.snapshot().isComposing { text += engine.rawInput }
        return finish(committing: text, selection: .kept, typed: text)
    }

    public var oneAtFileQuery: String? {
        let line = engineState.preedit, allPicked = engineState.candidates.isEmpty && !line.isEmpty && PinyinLine.Whole(line).picked == line
        guard let (text, _) = oneAt, selection == nil, !engineState.isComposing || allPicked else { return nil }
        let query = text.trimmingCharacters(in: .whitespaces)
        let path = query.hasPrefix("/") || query.hasPrefix("~")
        guard FileSearchRanking.searchesAsYouType(query), path || query.count <= 40 && query.split(separator: " ").count <= 3,
              Arithmetic.value(of: query) == nil, SearchResult.web(query) == nil else { return nil }
        return query
    }

    public func receiveOneAtFiles(_ results: [SearchResult], for query: String, isFinal: Bool = true) -> [Effect] {
        let current = oneAtFileQuery
        if let current, oneAtFiles.query != current {
            let keywords = FileSearchRanking.keywords(in: current)
            oneAtFiles.show(current, fits: { Self.stillMatches($0, keywords, for: current) })
        }
        let keywords = FileSearchRanking.keywords(in: current ?? "")
        let changed = oneAtFiles.receive(results.filter { !$0.matchedContent }, for: query, current: current, isFinal: isFinal,
                                         fits: { Self.stillMatches($0, keywords, for: current ?? "") })
        return changed ? [.showPanel] : []
    }

    func showOneAtFiles() {
        guard let query = oneAtFileQuery else { return }
        let keywords = FileSearchRanking.keywords(in: query)
        oneAtFiles.show(query, fits: { Self.stillMatches($0, keywords, for: query) })
    }

    enum ParkedForSelection: Equatable {
        case key(KeyEvent)
        case actionKeyTap
        case row(OneAt.Action)
    }

    enum SelectionReadKey {
        case edits
        case parks
        case settles
    }

    func whileSelectionIsRead(_ event: KeyEvent) -> SelectionReadKey? {
        guard selectionPending, draft.hasPrefix(commandTrigger) else { return nil }
        guard oneAt != nil, parkedForSelection == nil else { return .settles }
        let modifiers = event.modifiers.subtracting(.capsLock), lone = draft == commandTrigger && !engineState.isComposing
        if placesPick(event) { return .edits }
        let listsKey: Bool
        switch event.key {
        case .enter, .keypadEnter: listsKey = modifiers.isEmpty || modifiers == [.shift]
        case .escape: listsKey = modifiers.isEmpty
        case .tab: listsKey = modifiers.subtracting(.shift).isEmpty && (!lone || !oneAtRows.isEmpty)
        case .arrow(.up), .arrow(.down): listsKey = modifiers.isEmpty
        default: listsKey = false
        }
        if isActionKey(event) { return .parks }
        switch event.key {
        case .backspace, .arrow(.up), .arrow(.down):
            return modifiers.isEmpty ? .edits : .settles
        case .enter, .keypadEnter, .escape, .tab:
            return listsKey ? .parks : .settles
        default:
            guard modifiers.subtracting(.shift).isEmpty, let text = event.printableText, !text.isEmpty,
                  text.allSatisfy({ $0.isLetter || $0.isNumber || typesZhuyin && PinyinScheme.zhuyinInitials.contains($0) }) else { return .settles }
            return .edits
        }
    }

    public func settleSelectionRead(before event: KeyEvent) -> [Effect] {
        whileSelectionIsRead(event) == .settles ? selectionRead(nil) : []
    }

    public func selectionRead(_ selected: Selection?) -> [Effect] {
        guard selectionPending else { return [] }
        selectionPending = false
        let (parked, row) = (parkedForSelection, parkedOnRow)
        parkedForSelection = nil
        parkedOnRow = nil
        guard draft.hasPrefix(commandTrigger) else { return [] }
        if let selected, !Selection.isNone(selected.text) {
            selection = selected
            selectionFits = selected.text.count <= Self.maxSelectionLength
            oneAtCache = nil
        }
        let effects = forField([.updateMarkedText, .showPanel])
        switch parked {
        case let .key(event)?:
            return effects + doParked(on: row, doesRow: parkedKeyDoesRow(event)) { handleKeyDown(event).effects }
        case .actionKeyTap?:
            return effects + doParked(on: row, doesRow: true) { forField(actionKeyPressed() ?? []) }
        case let .row(action)?:
            guard oneAt != nil else { return effects }
            return effects + doParked(on: action, doesRow: true) {
                oneAtHighlight = oneAtRows.firstIndex(of: action) ?? oneAtHighlighted
                return forField(doOneAt(action, run: true))
            }
        case nil:
            return effects
        }
    }

    private func doParked(on row: OneAt.Action?, doesRow: Bool, _ done: () -> [Effect]) -> [Effect] {
        guard selection == nil, oneAt != nil, doesRow else { return done() }
        guard let row, let listed = oneAtRows.firstIndex(of: row) else { return forField(finishOneAsTyped()) }
        oneAtHighlight = listed
        return done()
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
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
