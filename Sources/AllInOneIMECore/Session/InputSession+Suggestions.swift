import Foundation

struct SuggestionsField {
    var composer: Composer?
    var token = ""
    var tokenAt: TimeInterval = 0
    var unasked = false
    var dead = false
    var showedRows = false
    var notLearned: [String] = []
    var rows: [SuggestionRow] = []
    var rowsToken: String?
    var chosen: Int?
    var moved = false
    var top = 0
    var hiddenFor: String?
    var shown = false
    var shift = 0
    var hint: String?
    var lastKeyAt: TimeInterval = 0
    var queryWait = 0
    var queryWaitFor: String?
    var refresh = 0
    var refreshDue: Date?
    var words: [String] = []
    var indent = ""
    var wordsPause = 0
    var wordsReading: Int?
    var ranges = false
    var selected: Range<Int>?
    var selectedToken = ""
    var tokenStart: Int?
    var extensionPins: [String: InputSession.ExtensionPin] = [:]
    var extensionsOnByDefault: Bool?
    var selectedComposing = false
}

extension InputSession {
    static let queryPause: TimeInterval = 0.15
    static let maxSuggestionRows = 100
    static let shownSuggestionRows = 5
    static let queryTimeout: TimeInterval = 3
    static let wordsPause: TimeInterval = 0.3

    struct ActiveSource {
        enum Origin {
            case plugin(InstalledPlugin, hosts: [String], scriptSHA256: String)
            case script(ScriptCommand, bundle: ExtensionBundle?, scriptSHA256: String, follows: Bool = false)
            case command(CustomCommand)
        }

        var origin: Origin
        var source: CompletionSource
        var key: CompletionSourceKey

        var timeout: TimeInterval {
            switch origin {
            case let .plugin(plugin, _, _): return plugin.manifest.timeout
            case .script: return ExtensionCompletionRunner.loadTimeout
            case let .command(command): return command.timeout
            }
        }

        var queryTimeout: TimeInterval { min(InputSession.queryTimeout, timeout) }

        var version: String {
            switch origin {
            case let .plugin(plugin, _, _): return plugin.manifest.version
            case let .script(_, _, sha, _): return sha + ":" + String(source.hashValue)
            case let .command(command): return String(command.hashValue)
            }
        }

        func read(_ data: Data) -> Result<CompletionList, CompletionOutput.Failure> {
            switch origin {
            case .plugin, .script: return CompletionOutput.read(data, digitsOnly: source.prefix == nil)
            case .command: return CompletionOutput.readProgram(data)
            }
        }

        func describe(_ failure: CompletionOutput.Failure) -> String {
            switch origin {
            case .plugin: return failure.message
            case .script, .command: return failure.programMessage
            }
        }

        func describe(failed error: Error) -> String {
            if error is CommandRunner.RunError { return UIText.describe(error) }
            if let error = error as? LocalizedError, let description = error.errorDescription, !description.isEmpty { return description }
            let text = String(describing: error)
            guard text.isEmpty else { return text }
            switch origin {
            case .plugin: return tr("插件出错了", "The plugin failed")
            case .script, .command: return tr("程序出错了", "The program failed")
            }
        }
    }

    struct ExtensionPin: Equatable {
        var digest: String?
        var follows: Bool
    }

    func extensionPin(_ command: ScriptCommand, config: Config) -> ExtensionPin {
        let id = command.id + "\u{0}" + command.extensionDirectory.path
        if let pin = suggesting.extensionPins[id] { return pin }
        let (store, root) = (services.suggestions.store, services.suggestions.extensionSourcesFolder)
        let follows = config.followsChanges(of: command, root: root)
        let pin = ExtensionPin(digest: follows ? nil : ExtensionDigest.of(command, root: root, sha256: store.sha256(of:)), follows: follows)
        suggesting.extensionPins[id] = pin
        return pin
    }

    func activeSources(_ settings: SuggestionsSettings, plugins: [InstalledPlugin]? = nil) -> [ActiveSource] {
        guard suggestionsSourcesMayBeOn(settings) else { return [] }
        let config = services.loadSettings()
        let store = services.suggestions.store
        var active: [ActiveSource] = []
        if settings.enabled.contains(where: { $0.plugin != CompletionSourceKey.scriptExtensions }) {
            for plugin in plugins ?? services.plugins(false) where !plugin.manifest.completions.isEmpty {
                let approvals = settings.enabled.filter { $0.plugin == plugin.name }
                guard !approvals.isEmpty, let script = plugin.scriptURL, let sha = store.sha256(of: script) else { continue }
                for source in plugin.manifest.completions where source.inactiveReason(config) == nil {
                    guard !settings.off.contains(CompletionSourceKey(plugin: plugin.name, source: source.name)),
                        let approval = approvals.first(where: { $0.holds(for: source, hosts: plugin.manifest.hosts, scriptSHA256: sha) })
                    else { continue }
                    active.append(
                        ActiveSource(
                            origin: .plugin(plugin, hosts: approval.hosts, scriptSHA256: approval.scriptSHA256),
                            source: source, key: CompletionSourceKey(plugin: plugin.name, source: source.name)))
                }
            }
        }
        if settings.enabled.contains(where: { $0.plugin == CompletionSourceKey.scriptExtensions }) || extensionSourcesOnByDefault(settings)
        {
            let index = services.loadExtensions(config, false)
            for command in index.enabled(config.disabledExtensions) {
                guard case let .success(source)? = command.completion, source.inactiveReason(config) == nil else { continue }
                let key = CompletionSourceKey(extension: command)
                guard !settings.off.contains(key) else { continue }
                let pin = extensionPin(command, config: config)
                guard
                    let approval = settings.enabled.first(where: { $0.plugin == key.plugin && $0.source == key.source })
                        ?? CompletionSourceApproval.byDefault(source, of: command, follows: pin.follows),
                    approval.holds(forScript: source, of: command, digest: pin.digest, follows: pin.follows)
                else { continue }
                active.append(
                    ActiveSource(
                        origin: .script(
                            command, bundle: index.bundle(of: command), scriptSHA256: approval.scriptSHA256,
                            follows: pin.follows),
                        source: source, key: key))
            }
        }
        for command in settings.commands where !(command.argv?.first ?? "").isEmpty {
            guard case let .success(source)? = command.suggestionSource, source.inactiveReason(config) == nil else { continue }
            let key = CompletionSourceKey(command: command.name)
            guard !active.contains(where: { $0.key == key }) else { continue }
            active.append(ActiveSource(origin: .command(command), source: source, key: key))
        }
        return active
    }

    func suggestionsOn(_ settings: SuggestionsSettings) -> Bool {
        guard settings.master != false, currentField.offersText else { return false }
        guard let app else { return true }
        return settings.apps.first { $0.key.caseInsensitiveCompare(app) == .orderedSame }?.value != false
    }

    func suggestionsMayShow() -> Bool {
        let settings = services.suggestions.settings()
        return (typedOn.coding || suggestionsSourcesMayBeOn(settings)) && suggestionsOn(settings)
    }

    func suggestionsSourcesMayBeOn(_ settings: SuggestionsSettings) -> Bool {
        !settings.enabled.isEmpty || !settings.commands.isEmpty || extensionSourcesOnByDefault(settings)
    }

    func extensionSourcesOnByDefault(_ settings: SuggestionsSettings) -> Bool {
        if let known = suggesting.extensionsOnByDefault { return known }
        let config = services.loadSettings()
        let on = services.loadExtensions(config, false).enabled(config.disabledExtensions).contains { command in
            guard case let .success(source)? = command.completion, source.inactiveReason(config) == nil,
                !settings.off.contains(CompletionSourceKey(extension: command))
            else { return false }
            return extensionPin(command, config: config).follows
        }
        suggesting.extensionsOnByDefault = on
        return on
    }

    func codeReadsTheField() -> Bool {
        typedOn.coding && !terminal && !fieldIsPrivate(unknown: true)
            && SuggestionsAppClass(app: app, terminal: terminal) != .none && suggestionsOn(services.suggestions.settings())
    }

    func codeHoldsTheWord() -> Bool { codeReadsTheField() }

    var composesBesidesCodeWord: Bool { typedOn.isComposing && typedOn.codeWord == nil }

    func suggestionsWantPasswordField() -> Bool {
        passwordField == nil && suggestionsMayShow()
    }

    var suggestionsHoldTheCaret: Bool {
        suggesting.shown || typedOn.coding || agentResult != nil
    }

    func suggestionsFocused() {
        shiftHold.resync(shiftDown: services.suggestions.shiftDown())
        let (refresh, shift, composer) = (suggesting.refresh, suggesting.shift, suggesting.composer)
        suggesting = SuggestionsField(composer: composer)
        (suggesting.refresh, suggesting.shift) = (refresh, shift + 1)
        services.suggestions.store.listen(ObjectIdentifier(self), tasks.deliver)
        suggestionsMaintain(prune: true)
    }

    func suggestionsLeft() {
        let shown = suggesting.shown
        let (refresh, shift, notLearned) = (suggesting.refresh, suggesting.shift, suggesting.notLearned)
        suggesting = SuggestionsField(composer: suggesting.composer)
        (suggesting.refresh, suggesting.shift, suggesting.notLearned) = (refresh, shift + 1, notLearned)
        services.suggestions.store.listen(ObjectIdentifier(self), nil)
        if shown { emit(.panel(nil)) }
    }

    package var tokenInField: String {
        let (token, word) = (suggesting.token, composer.codeWord ?? "")
        return token.hasSuffix(word) ? String(token.dropLast(word.count)) : token
    }

    package var suggestionsShown: Bool { suggesting.shown }

    public func caretLeft() -> [SessionOutput] {
        collect {
            autocompleteLeft(.unseen)
            agentResultHide()
            suggestionsClicked()
        }
    }

    func suggestionsSettingsChanged() {
        suggestionsMaintain(prune: true)
        suggestionsUpdate()
    }

    func suggestionsClicked() {
        suggestionsBoundary()
        suggestionsUpdate()
    }

    func suggestionsSecure() { suggestionsClicked() }

    func suggestionsPick(_ index: Int) -> Bool {
        guard suggesting.shown, index >= 0, suggesting.rows.indices.contains(suggesting.top + index) else { return false }
        suggestionsInsert(suggesting.rows[suggesting.top + index], key: nil)
        return true
    }

    func suggestionsScroll(_ steps: Int) -> Bool {
        guard suggesting.shown, !suggesting.rows.isEmpty else { return false }
        let count = suggesting.rows.count
        let from = suggesting.chosen ?? (steps > 0 ? -1 : count)
        let target = min(max(from.saturatingAdding(steps), 0), count - 1)
        if steps != 0, target != suggesting.chosen { suggestionsChoose(target) }
        return true
    }

    func suggestionsChoose(_ index: Int) {
        (suggesting.chosen, suggesting.moved) = (index, true)
        suggestionsReveal()
        suggestionsShow()
    }

    func suggestionsReveal() {
        let shown = Self.shownSuggestionRows
        if let chosen = suggesting.chosen {
            if chosen < suggesting.top {
                suggesting.top = chosen
            } else if chosen >= suggesting.top + shown {
                suggesting.top = chosen - shown + 1
            }
        }
        suggesting.top = min(max(suggesting.top, 0), max(suggesting.rows.count - shown, 0))
    }

    func suggestionsAnswered() {
        suggestionsMaintain()
        suggestionsUpdate()
    }

    func suggestionsTimer(_ timer: SuggestionsTimer) {
        switch timer {
        case let .holdHint(press), let .hold(press):
            guard press == suggesting.shift, let held = shiftHold.held, !secureInputActive(), typedOn.voice == .off else { return }
            guard services.suggestions.shiftHeld() else { return suggestionsModifiersMissed(shiftDown: false) }
            switch shiftHold.poll(pointerUsed: services.pointerUsedWithin(held)) {
            case .toggle?:
                shiftHold.cancel()
                holdHintEnds()
                shiftHoldToggles()
            case .hint?:
                if !typedOn.coding, shiftHoldTranslates, let hint = services.suggestions.holdHint() {
                    suggesting.hint = hint
                    say(hint, lasting: TranslateMode.ShiftHold.toggleAfter - TranslateMode.ShiftHold.hintAfter + 0.3)
                }
            case nil:
                if shiftHold.held == nil { holdHintEnds() }
            }
        case let .query(wait):
            guard wait == suggesting.queryWait, suggesting.queryWaitFor == suggesting.token else { return }
            let paused = services.uptime() - suggesting.lastKeyAt
            guard paused >= Self.queryPause - 0.01 else {
                emit(.startTimer(.suggestions(.query(wait)), after: Self.queryPause - paused))
                return
            }
            suggesting.queryWaitFor = nil
            suggestionsUpdate(askAgain: true)
        case let .refresh(count):
            guard count == suggesting.refresh else { return }
            suggesting.refreshDue = nil
            suggestionsMaintain()
            suggestionsUpdate()
        case let .words(pause):
            guard pause == suggesting.wordsPause, codeReadsTheField() else { return }
            suggesting.wordsReading = pause
            emit(.readField(id: -pause, focus: fieldSession))
        }
    }

    func suggestionsFieldRead(_ context: FieldContext, pause: Int) {
        guard pause == suggesting.wordsReading else { return }
        suggesting.wordsReading = nil
        guard context.read.contains(.secure), !context.secure, codeReadsTheField(), context.read.contains(.text),
            let text = context.text
        else { return }
        (suggesting.words, suggesting.indent) = (CodingRows.words(text), CodingRows.indent(text.before))
        log.notice("suggestions: the field's words read (\(suggesting.words.count))")
        if !suggesting.token.isEmpty { suggestionsUpdate() }
    }

    func suggestionsModifiers(_ change: ModifierChange) {
        if shiftHold.flagsChanged(key: change.key, modifiers: change.modifiers), shiftHoldTranslates {
            suggesting.shift += 1
            emit(.startTimer(.suggestions(.holdHint(suggesting.shift)), after: TranslateMode.ShiftHold.hintAfter))
            emit(.startTimer(.suggestions(.hold(suggesting.shift)), after: TranslateMode.ShiftHold.toggleAfter))
        } else if shiftHold.held == nil {
            suggesting.shift += 1
            holdHintEnds()
        }
    }

    func holdHintEnds() {
        guard let hint = suggesting.hint else { return }
        suggesting.hint = nil
        _ = endNotice(hint)
    }

    func suggestionsModifiersMissed(shiftDown: Bool) {
        shiftHold.resync(shiftDown: shiftDown)
        suggesting.shift += 1
        holdHintEnds()
    }

    public func otherAppActivated() -> [SessionOutput] {
        collect { modifiersMissed(shiftDown: services.suggestions.shiftDown()) }
    }

    func suggestionsFieldWants(for key: KeyEvent) -> FieldContext.Parts {
        var wants: FieldContext.Parts = []
        if suggesting.shown
            || !terminal && !suggesting.dead && (!suggesting.token.isEmpty || Self.typesTokenCharacter(key))
                && suggestionsMayShow()
        {
            wants.insert(.selectedRange)
        }
        if let row = suggestionsRowPut(by: key), row.insertion.contains(where: \.isNewline), codeReadsTheField() {
            wants.insert(.text)
        }
        return wants
    }

    static func typesTokenCharacter(_ key: KeyEvent) -> Bool {
        (key.printableText ?? "").contains { SuggestionsToken.isTokenCharacter(Character(SuggestionsToken.normalized(String($0)))) }
    }

    func suggestionsRowPut(by key: KeyEvent) -> SuggestionRow? {
        guard suggesting.shown, !composesBesidesCodeWord, key.modifiers.subtracting(.capsLock).subtracting(.sides).isEmpty else {
            return nil
        }
        switch key.key {
        case .tab, .enter, .keypadEnter: return suggestionsChosenRow()
        default: return nil
        }
    }

    func suggestionsChosenRow() -> SuggestionRow? {
        suggesting.chosen.flatMap { suggesting.rows.indices.contains($0) ? suggesting.rows[$0] : nil }
    }

    func suggestionsBeforeKey(_ event: KeyEvent, _ context: FieldContext) -> Bool? {
        shiftHold.keyDown()
        suggesting.shift += 1
        holdHintEnds()
        suggesting.lastKeyAt = services.uptime()
        suggesting.selected = context.read.contains(.selectedRange) ? context.selectedRange : nil
        suggesting.selectedToken = suggesting.token
        suggesting.ranges = suggesting.selected != nil
        suggesting.selectedComposing = composesBesidesCodeWord
        if context.read.contains(.text), let text = context.text, CodingRows.indent(text.before) != suggesting.indent,
            codeReadsTheField()
        {
            suggesting.indent = CodingRows.indent(text.before)
            if suggesting.shown { suggestionsUpdate() }
        }
        guard suggesting.shown, !suggesting.rows.isEmpty, !composesBesidesCodeWord,
            event.modifiers.subtracting(.capsLock).subtracting(.sides).isEmpty, Self.rowsKeys.contains(event.key)
        else { return nil }
        if caretMayHaveMoved(within: services.uptime() - suggesting.tokenAt) {
            log.notice("suggestions: the pointer was used since the token's last key: the token ends, the key is the app's")
            suggestionsBoundary()
            suggestionsUpdate()
            return nil
        }
        switch event.key {
        case .tab, .enter, .keypadEnter:
            guard let row = suggestionsChosenRow() else { return nil }
            suggestionsInsert(row, key: event)
            return true
        case .arrow(.down), .arrow(.up):
            emit(.rowsTookKey)
            let (count, down) = (suggesting.rows.count, event.key == .arrow(.down))
            suggestionsChoose(suggesting.chosen.map { ($0 + (down ? 1 : -1) + count) % count } ?? (down ? 0 : count - 1))
            return true
        case .arrow(.right), .escape:
            emit(.rowsTookKey)
            suggesting.hiddenFor = suggesting.token
            if let word = typedOn.codeWord {
                perform(typedOn.endCodeWord())
                lastTyped.typedIn(word, at: ProcessInfo.processInfo.systemUptime)
            }
            suggestionsUpdate()
            return true
        default:
            return nil
        }
    }

    static let rowsKeys: [Key] = [.tab, .enter, .keypadEnter, .arrow(.down), .arrow(.up), .arrow(.right), .escape]

    func suggestionsAfterKey(
        _ key: KeyEvent, handled: Bool, inserted: String, held: (before: String, after: String) = ("", ""),
        context: FieldContext
    ) {
        guard !fieldIsPrivate(unknown: false), !PasswordManagers.contains(app) else { return suggestionsSecure() }
        let now = services.uptime()
        let mayShow = suggestionsMayShow()
        var held = held
        if mayShow, !suggesting.token.isEmpty, caretMayHaveMoved(within: now - suggesting.tokenAt) {
            let unasked = suggesting.unasked
            suggestionsBoundary()
            suggesting.dead = unasked
            held.before = ""
        }
        let started = suggesting.token.isEmpty
        let left = inserted + held.after
        let typed = left.hasPrefix(held.before) ? String(left.dropFirst(held.before.count)) : inserted
        let heldBack = !held.before.isEmpty && left == String(held.before.dropLast())
        if !typed.isEmpty {
            suggestionsTyped(typed)
        } else if heldBack || !handled, key.key.modifierKind == nil, key.key != .capsLock, key.key != .function {
            let plain = key.modifiers.subtracting(.capsLock).subtracting(.sides).isDisjoint(with: [.command, .control, .option])
            if key.key == .backspace, plain, !suggesting.token.isEmpty {
                suggesting.token.removeLast()
                if suggesting.token.isEmpty { suggestionsBoundary() }
            } else {
                suggestionsBoundary()
            }
        }
        suggestionsFollowed(started: started, mayShow: mayShow, at: now)
        suggestionsPlaceToken(typed: typed, key: key)
        if codeReadsTheField() {
            if context.read.contains(.text), let text = context.text {
                (suggesting.words, suggesting.indent) = (CodingRows.words(text), CodingRows.indent(text.before))
            }
            if !typed.isEmpty || key.key == .backspace {
                suggesting.wordsPause += 1
                emit(.startTimer(.suggestions(.words(suggesting.wordsPause)), after: Self.wordsPause))
            }
        }
        suggestionsUpdate()
    }

    func suggestionsGhostTaken(_ text: String) {
        let started = suggesting.token.isEmpty
        suggestionsTyped(text)
        suggestionsFollowed(started: started, mayShow: suggestionsMayShow(), at: services.uptime())
    }

    private func suggestionsPlaceToken(typed: String, key: KeyEvent) {
        suggesting.tokenStart = nil
        guard let selected = suggesting.selected, !suggesting.selectedComposing, !suggesting.token.isEmpty else { return }
        let before = suggesting.selectedToken
        let followed =
            typed.isEmpty
            ? key.key == .backspace && selected.isEmpty && before.count == suggesting.token.count + 1 && before.hasPrefix(suggesting.token)
            : suggesting.token == before + typed
        let start = selected.lowerBound.subtractingReportingOverflow(before.utf16.count)
        if followed, !start.overflow, start.partialValue >= 0 { suggesting.tokenStart = start.partialValue }
    }

    private func suggestionsFollowed(started: Bool, mayShow: Bool, at now: TimeInterval) {
        if mayShow || started || suggesting.token.isEmpty { suggesting.tokenAt = now }
        suggesting.unasked = !mayShow && !suggesting.token.isEmpty
    }

    func suggestionsTyped(_ text: String) {
        lazy var trigger = services.loadSettings().triggerWhileOn
        for character in text {
            let normalized = Character(SuggestionsToken.normalized(String(character)))
            guard SuggestionsToken.isTokenCharacter(normalized) else {
                suggestionsBoundary()
                continue
            }
            if suggesting.token.isEmpty, !suggesting.dead, normalized == "@" || String(normalized) == trigger {
                suggesting.dead = true
            }
            guard !suggesting.dead else { continue }
            suggesting.token.append(character)
            if suggesting.token.count > 96 { suggesting.dead = true }
        }
    }

    func suggestionsPrefixFinished(by typed: String) -> Bool {
        let appClass = SuggestionsAppClass(app: app, terminal: terminal)
        let settings = services.suggestions.settings()
        guard !suggesting.dead, appClass != .none, !fieldIsPrivate(unknown: true),
            suggestionsSourcesMayBeOn(settings), suggestionsOn(settings)
        else { return false }
        let start = SuggestionsToken.normalized(suggesting.token + typed).lowercased()
        let insert = settings.insert(for: app)
        return activeSources(settings).contains { active in
            guard let prefix = active.source.prefix, PluginRows.templates(active.source, appClass, insert: insert) != nil
            else { return false }
            return SuggestionsToken.normalized(prefix).lowercased().hasPrefix(start)
        }
    }

    func suggestionsBoundary() {
        if suggesting.showedRows {
            let normalized = SuggestionsToken.normalized(suggesting.token).lowercased()
            suggesting.notLearned = Array(
                (suggesting.notLearned + [normalized, SuggestionsToken.identifier(endingAt: normalized)])
                    .suffix(16))
        }
        suggesting.token = ""
        suggesting.tokenStart = nil
        suggesting.dead = false
        suggesting.showedRows = false
        suggesting.hiddenFor = nil
    }

    func suggestionsKeepFromLearning(_ word: String) -> Bool {
        let key = word.lowercased()
        if suggesting.notLearned.contains(key) { return true }
        guard suggesting.showedRows else { return false }
        return SuggestionsToken.identifier(endingAt: SuggestionsToken.normalized(suggesting.token).lowercased()) == key
    }

    func suggestionsInsert(_ row: SuggestionRow, key: KeyEvent?) {
        if key != nil { emit(.rowByKey) }
        if row.replaces, suggesting.ranges, let range = suggestionsTokenRange() {
            let word = typedOn.codeWord ?? ""
            if !word.isEmpty { perform(typedOn.endCodeWord(inserting: "")) }
            let end = max(range.lowerBound, range.upperBound - word.utf16.count)
            let token = suggesting.token
            let expected = !word.isEmpty && token.hasSuffix(word) ? String(token.dropLast(word.count)) : token
            emit(.checkNextReplace(ReplacementCheck(expected: expected, otherwise: word + row.rest(ranges: false))))
            emit(.replace(row.insertion, range: range.lowerBound..<end))
            lastTyped.forget()
            followEnglishInserted(row.insertion)
            if let pick = row.pick { services.suggestions.recordPick(pick) }
            log.notice("suggestions: a row put in the token's place (\(row.insertion.count) characters)")
            suggesting.showedRows = true
            suggestionsBoundary()
            suggestionsUpdate()
            if let key { autocompleteAfterKey(key, handled: true, inserted: row.insertion) }
            return
        }
        let rest = row.rest(ranges: suggesting.ranges && !row.replaces)
        let text = (typedOn.codeWord ?? "") + rest
        if typedOn.codeWord != nil {
            perform(typedOn.endCodeWord(inserting: text))
        } else if !rest.isEmpty {
            emit(.commit(intoField(rest)))
            lastTypedPutIn(intoField(rest), byKey: key != nil)
            followEnglishInserted(rest)
        }
        if row.caretBack > 0, suggesting.ranges, !rest.isEmpty {
            emit(.moveCaret(back: min(row.caretBack, rest.utf16.count), after: text))
            lastTyped.forget()
        }
        if let pick = row.pick { services.suggestions.recordPick(pick) }
        log.notice(
            text.isEmpty
                ? "suggestions: a row put nothing in: \(suggestionsNothingPutIn(row))"
                : "suggestions: a row put in (\(rest.count) characters)")
        suggesting.showedRows = true
        suggestionsBoundary()
        suggestionsUpdate()
        if let key { autocompleteAfterKey(key, handled: true, inserted: text) }
    }

    func suggestionsUpdate(askAgain: Bool = false) {
        let sameToken = suggesting.rowsToken == suggesting.token
        if !sameToken { (suggesting.moved, suggesting.top) = (false, 0) }
        let rows = suggestionsRows(askAgain: askAgain)
        let wasChosen = suggestionsChosenRow()
        suggesting.rows = rows
        suggesting.rowsToken = suggesting.token
        if rows.isEmpty {
            suggesting.chosen = nil
        } else if suggesting.moved {
            suggesting.chosen =
                wasChosen.flatMap { row in rows.firstIndex { $0.isSame(as: row) } }
                ?? suggesting.chosen.map { min($0, rows.count - 1) }
        } else {
            suggesting.chosen = rows.firstIndex { !$0.rest(ranges: suggesting.ranges).isEmpty }
        }
        suggestionsReveal()
        if !rows.isEmpty {
            suggesting.showedRows = true
            if autocomplete.suggestion != nil || autocomplete.reading != nil || autocomplete.asked != nil {
                autocompleteEnded(.unseen)
                autocomplete.pause += 1
                (autocomplete.reading, autocomplete.asked) = (nil, nil)
                tasks.cancel(.autocomplete)
            }
        }
        suggestionsShow()
    }

    func suggestionsShow() {
        if !suggesting.rows.isEmpty {
            suggesting.shown = true
            if let panel = suggestionsPanel() { emit(.panel(panel)) }
        } else if suggesting.shown {
            suggesting.shown = false
            emit(.panel(typedOn.wantsPanel ? panelModel() : nil))
        }
    }

    func suggestionsRows(askAgain: Bool) -> [SuggestionRow] {
        guard !suggesting.token.isEmpty, !suggesting.dead, suggesting.hiddenFor != suggesting.token,
            !composesBesidesCodeWord, !typedOn.wantsPanel, !fieldIsPrivate(unknown: true)
        else { return [] }
        let appClass = SuggestionsAppClass(app: app, terminal: terminal)
        let s = services.suggestions
        let settings = s.settings()
        guard appClass != .none, suggestionsOn(settings) else { return [] }
        let now = s.now()
        let t = InterfaceWords(language: UIText.language)
        let scores = Frecency.scores(s.loadPicks())
        var rows: [SuggestionRow] = []
        let token = suggesting.token
        let insert = settings.insert(for: app)
        let replacing = suggestionsReplace
        for active in activeSources(settings) {
            guard let after = PluginRows.afterPrefix(token, active.source),
                PluginRows.templates(active.source, appClass, insert: insert) != nil
            else { continue }
            s.store.markUsed(active.key, now: now)
            if active.source.list { suggestionsLoadIfDue(active, settings: settings, now: now) }
            let list = active.source.list ? s.store.list(active.key) : nil
            let lowered = after.lowercased()
            let answers = active.source.query && active.source.prefix != nil ? s.store.answers(active.key, for: lowered, now: now) : []
            let picked = Set(scores.keys.filter { $0.plugin == active.key.plugin && $0.source == active.key.source }.map(\.match))
            rows += PluginRows.rows(
                token, key: active.key, source: active.source,
                lists: (list.map { [$0.items] } ?? []) + answers.map(\.items), madeAt: list?.madeAt, appClass: appClass,
                insert: insert, replacing: replacing, picked: picked, limit: Self.maxSuggestionRows, in: t)
            if active.source.query, active.source.prefix != nil, after.count >= active.source.queryMinChars {
                suggestionsQuery(active, text: after, answers: answers, askAgain: askAgain, now: now)
            }
        }
        rows = Frecency.ordered(rows, scores: scores)
        if typedOn.coding {
            let identifier = SuggestionsToken.identifier(endingAt: SuggestionsToken.normalized(token))
            rows += Frecency.ordered(
                CodingRows.rows(
                    identifier, pack: codePack(services.loadSettings()),
                    words: terminal ? [] : suggesting.words, indent: suggesting.indent,
                    appClass: appClass, in: t), scores: scores)
        }
        return Array(rows.prefix(Self.maxSuggestionRows))
    }

    func suggestionsPanel() -> PanelModel? {
        guard suggesting.shown, let first = suggesting.rows.first else { return nil }
        let t = InterfaceWords(language: UIText.language)
        let all = suggesting.rows.count
        let window = min(suggesting.top, max(all - Self.shownSuggestionRows, 0))..<min(suggesting.top + Self.shownSuggestionRows, all)
        let rows = window.map { index in
            let row = suggesting.rows[index]
            return PanelModel.Row(label: "", text: row.text, comment: row.comment, kind: .candidate, choice: index)
        }
        let enter = Platform.current.terms.enter
        let footer = t.tr("Tab 或 \(enter) 上屏 · ↑↓ 选择 · → 或 Esc 关闭", "Tab or \(enter) insert · ↑↓ choose · → or Esc close")
        let shown = suggestionsChosenRow() ?? suggesting.rows[window.lowerBound]
        var detail = shown.source
        if let madeAt = shown.madeAt ?? first.madeAt, let age = Self.listAge(madeAt, now: services.suggestions.now(), in: t) {
            detail += " · " + age
        }
        if all > Self.shownSuggestionRows { detail += " · \(window.lowerBound + 1)–\(window.upperBound) / \(all)" }
        let highlighted = suggesting.chosen.flatMap { window.contains($0) ? $0 - window.lowerBound : nil }
        return keyHinted(PanelModel(rows: rows, highlighted: highlighted, footer: footer, detail: notice ?? detail))
    }

    static func listAge(_ madeAt: Date, now: Date, in t: InterfaceWords) -> String? {
        let seconds = now.timeIntervalSince(madeAt)
        guard seconds >= 600, seconds < Double(Int.max) else { return nil }
        return RelativeTime.ago(madeAt, now: now, language: t.language, style: .short)
    }

    func suggestionsMaintain(prune: Bool = false) {
        let s = services.suggestions
        if prune { (suggesting.extensionPins, suggesting.extensionsOnByDefault) = ([:], nil) }
        let settings = s.settings()
        let plugins = services.plugins(false)
        let active = activeSources(settings, plugins: plugins)
        let committed = s.store.commit(
            now: s.now(), folder: s.cacheFolder,
            versions: Dictionary(active.map { ($0.key, $0.version) }, uniquingKeysWith: { a, _ in a }))
        if !committed.cached.isEmpty { log.notice("suggestions: \(committed.cached.count) list(s) read from the cache") }
        for key in committed.statusChanged {
            if let status = s.store.status(plugin: key.plugin, source: key.source) {
                log.notice(
                    "suggestions: a list \(status.error == nil ? "loaded (\(status.items) items)" : "failed\(status.paused ? ", paused" : "")")"
                )
                s.reportStatus(status)
            }
        }
        if prune, s.settingsValid() {
            let config = services.loadSettings()
            let declared = services.loadExtensions(config, false).commands
            s.store.prune(keeping: settings.sourceKeys(extensions: declared), folder: s.cacheFolder)
            var lapsed = CompletionSourceApproval.lapsed(settings.enabled, plugins: plugins, sha256: s.store.sha256)
            if settings.enabled.contains(where: { $0.plugin == CompletionSourceKey.scriptExtensions }) {
                let (follows, digest) = (
                    { self.extensionPin($0, config: config).follows }, { self.extensionPin($0, config: config).digest }
                )
                lapsed += CompletionSourceApproval.lapsed(settings.enabled, extensions: declared, follows: follows, digest: digest)
                let followed = CompletionSourceApproval.followed(settings.enabled, extensions: declared, follows: follows)
                if !followed.isEmpty {
                    log.notice(
                        "suggestions: \(followed.count) script extension source(s) changed, kept on (their own, or a trusted source's)")
                    s.approvalsFollowed(followed)
                }
            }
            if !lapsed.isEmpty {
                log.notice(
                    "suggestions: \(lapsed.count) source(s) no longer approved (their plugin or extension changed): off until enabled again"
                )
                s.approvalsLapsed(lapsed)
            }
        }
        guard settings.master != false, !secureInputActive(), SuggestionsAppClass(app: app, terminal: terminal) != .none else { return }
        let lists = active.filter(\.source.list)
        let now = s.now()
        for source in lists { suggestionsLoadIfDue(source, settings: settings, now: now) }
        let due = s.store.nextDue(lists.map { ($0.key, $0.source.refresh) }, now: now)
        guard due != suggesting.refreshDue else { return }
        suggesting.refreshDue = due
        suggesting.refresh += 1
        if let due { emit(.startTimer(.suggestions(.refresh(suggesting.refresh)), after: max(due.timeIntervalSince(now), 1))) }
    }

    func suggestionsLoadIfDue(_ active: ActiveSource, settings: SuggestionsSettings, now: Date) {
        let s = services.suggestions
        if let folder = s.cacheFolder {
            _ = s.store.readCache(active.key, in: folder, from: ObjectIdentifier(self), starter: tasks.deliver)
        }
        let request = settings.refreshes.last { $0.plugin == active.key.plugin && $0.source == active.key.source }
        let plan = s.store.plan(
            active.key, refresh: active.source.refresh, timeout: active.timeout,
            version: active.version, request: request, now: now)
        if plan.resumed, let status = s.store.status(active.key) { s.reportStatus(status) }
        guard plan.load else { return }
        let id = s.store.startLoad(active.key, now: now)
        let fetch = suggestionsFetch(active, query: nil)
        let (store, deliver, key) = (s.store, tasks.deliver, active.key)
        let session = ObjectIdentifier(self)
        log.notice("suggestions: loading a list")
        SuggestionsWork.start {
            let result: Result<SuggestionsStore.LoadedList, SuggestionsStore.LoadFailure>
            do {
                switch active.read(try await fetch()) {
                case let .success(list): result = .success(SuggestionsStore.LoadedList(list))
                case let .failure(failure): result = .failure(.init(message: active.describe(failure)))
                }
            } catch {
                result = .failure(.init(message: active.describe(failed: error)))
            }
            store.deposit(key, .load(id: id, result), from: session, starter: deliver)
        }
    }

    func suggestionsQuery(
        _ active: ActiveSource, text: String, answers: [(text: String, items: CompletionItems)],
        askAgain: Bool, now: Date
    ) {
        let s = services.suggestions
        let lowered = text.lowercased()
        guard answers.first?.text != lowered, !s.store.queriesRest(active.key, now: now) else { return }
        let inFlight = s.store.queryInFlight(active.key, timeout: active.queryTimeout, now: now)
        if let inFlight, lowered.hasPrefix(inFlight) { return }
        if let longest = answers.first {
            let token = SuggestionsToken.normalized(suggesting.token).lowercased()
            guard
                PluginRows.count(longest.items, answering: token, active.source, upTo: Self.shownSuggestionRows) < Self.shownSuggestionRows
            else { return }
            guard askAgain else {
                if suggesting.queryWaitFor != suggesting.token {
                    suggesting.queryWait += 1
                    suggesting.queryWaitFor = suggesting.token
                    let waited = services.uptime() - suggesting.lastKeyAt
                    emit(.startTimer(.suggestions(.query(suggesting.queryWait)), after: max(Self.queryPause - waited, 0.01)))
                }
                return
            }
        }
        let id = s.store.startQuery(active.key, text: lowered, now: now)
        let fetch = suggestionsFetch(active, query: text)
        let (store, deliver, key) = (s.store, tasks.deliver, active.key)
        let session = ObjectIdentifier(self)
        log.notice("suggestions: a query asked (\(text.count) characters)")
        let task = SuggestionsWork.start {
            var items: CompletionItems?
            do {
                if case let .success(list) = active.read(try await fetch()) { items = CompletionItems(list.items) }
            } catch {}
            store.deposit(
                key, .query(id: id, text: lowered, items: items, cancelled: Task.isCancelled), from: session,
                starter: deliver)
        }
        s.store.setQueryTask(active.key, id: id, task: task)
    }

    func suggestionsFetch(_ active: ActiveSource, query: String?) -> @Sendable () async throws -> Data {
        let s = services.suggestions
        switch active.origin {
        case let .script(command, bundle, sha, follows):
            let (runtime, preferences, config) = (s.extensionRuntime, services.extensionPreferences, services.loadSettings())
            let (store, root) = (s.store, s.extensionSourcesFolder)
            let (processes, language) = (Platform.current.processes, UIText.chinese ? "zh" : "en")
            let timeout = query == nil ? active.timeout : active.queryTimeout
            return {
                let values = bundle.map { preferences($0, config) } ?? [:]
                if let missing = bundle?.missing(values).first { throw ExtensionCompletionError.missingPreference(missing.title) }
                let environment = command.completionEnvironment(
                    query == nil ? .load : .query, base: processes.environment,
                    language: language, preferences: values)
                let call = ExtensionCompletionCall(
                    command: command, environment: environment, timeout: timeout, scriptSHA256: sha,
                    followsChanges: follows, sourcesFolder: root, sha256: { store.sha256(of: $0) })
                if let query { return try await runtime.query(query, call) }
                return try await runtime.load(call)
            }
        case let .plugin(plugin, hosts, sha):
            let call = CompletionCall(
                plugin: plugin, source: active.source,
                context: CompletionContext(source: active.source.name, preferences: [:], language: UIText.pluginLanguage),
                timeout: query == nil ? active.timeout : active.queryTimeout, hosts: hosts, scriptSHA256: sha)
            let (runtime, preferences) = (s.runtime, completionPreferences(plugin))
            return {
                var call = call
                call.context.preferences = preferences()
                if let query { return try await runtime.query(query, call) }
                return try await runtime.load(call)
            }
        case let .command(command):
            let runtime = s.commandRuntime
            return {
                if let query { return try await runtime.query(query, command) }
                return try await runtime.list(command)
            }
        }
    }

    func completionPreferences(_ plugin: InstalledPlugin) -> @Sendable () -> [String: String] {
        let read = services.suggestions.preferences
        return { PluginPreference.values(for: plugin, set: read(plugin)) }
    }

    func shiftHoldToggles() {
        guard !secureInputActive(), shiftHoldTranslates else { return }
        let s = services.suggestions
        guard !typedOn.coding else {
            log.notice("a long press of Shift in Code: Translate as You Type isn't available there")
            say(InterfaceWords(language: UIText.language).tr("代码输入里不能边打边译", "Translate as You Type isn't available in Code"))
            return
        }
        let on = !s.translateAsYouType()
        s.setTranslateAsYouType(on)
        log.notice("Translate as You Type \(on ? "on" : "off") (a long press of Shift)")
    }
}
