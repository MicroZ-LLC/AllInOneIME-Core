import Foundation

struct SessionSendableBox<Value>: @unchecked Sendable { let value: Value }

public final class InputSession {
    public let composer: Composer
    public var services: SessionServices
    public let tasks: SessionTasks

    public private(set) var field = FieldInfo()
    public var notice: String?
    var preeditShown: PanelModel.Input?
    public private(set) var lastElapsed: TimeInterval?
    public private(set) var lastFromCache = false
    public private(set) var lastHidden = 0
    public private(set) var lastShortened = false
    public private(set) var lastNote: String?
    public private(set) var lastAnswer: PanelPresenter.Answer?
    var questionSessionWarmed = false
    public private(set) var agent = AgentKind.claude
    public private(set) var agentCommand: [String] = []
    public private(set) var agentPageContext = true
    public private(set) var typeOutRate = TypeOut.defaultRate
    public private(set) var typeOutVaries = false
    public private(set) var typeOutMistakes = false
    public var waitsForPage: Bool { !pageWaiters.isEmpty || !checkWaiters.isEmpty || launchesHeld.values.contains { !$0.isEmpty } }

    public static var progressNoticeLimit: TimeInterval {
        get { progressLimit.withLock { $0 } }
        set { progressLimit.withLock { $0 = newValue } }
    }
    private static let progressLimit = Locked<TimeInterval>(initialState: 20)

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")
    var log: CoreLog { Self.log }

    private var engine: PinyinEngine?
    var englishWords: EnglishWordsEngine?
    private var englishWordsMadeOf: [String]?
    private var selectedSchema: String?
    private var removedCandidates = RemovedCandidates.Given()
    var englishModeWords = EnglishModeWords()
    var appliedDefaultInput: Input?
    var startingCorrection = StartingCorrection()
    private var deadKeys = DeadKeyComposer()
    var lastTyped = LastTyped()
    var autoLanguage = AutoLanguageField()
    var autocomplete = AutocompleteField()
    var suggesting = SuggestionsField()
    var clipboard = ClipboardHistoryField()
    var weekStatsRuns = WeekStatsRuns()
    public var clipboardPanelAllowed = true
    var passwordField: PasswordField?
    var passwordFieldAsked = -1, frontAwaitsField: (id: Int, focus: Int, composerWaits: Bool)?
    var keyField: FieldInfo?
    private var panelWheelAt: TimeInterval?
    lazy var shiftHold = TranslateMode.ShiftHold(now: { [weak self] in self?.services.uptime() ?? 0 },
                                                 pointer: { [weak self] in self?.services.suggestions.pointer() ?? .zero },
                                                 stickyKeys: { [weak self] in self?.services.suggestions.stickyKeys() ?? false })
    private var secureNoticeShown = false
    private var secureKey = false
    private var passwordFieldRefusal: String?
    var keyContext: FieldContext?
    var keptDraft: KeptDraft?
    var keyBeingHandled: KeyEvent?
    var fieldText: FieldText?
    private var selectionReported: Range<Int>??
    private var selectionReading: Int?
    private var selectionReads = 0
    var fieldSession = 0
    private var noticeToken = 0
    private var voiceArmToken = 0
    var voiceHeardAt: TimeInterval = 0
    private var lastInserted: String?
    private var catalog = CatalogCache()
    private var pluginsRescannedIn = -1
    private var pluginsTaken: [InstalledPlugin] = []
    private var checkedCommands: [Command] = []
    private var checkedAgent: [String] = []
    private var missingCommands: Set<String> = []
    private var missingCheckWaiting = false
    private var programCheck = 0
    private var scriptRun: (request: Int, run: Int)?
    private var scriptStarted = Date()
    private(set) var preparingScripts: [Int: (script: ScriptCommand, arguments: [String])] = [:]
    var wokenPage: PageSource?
    var pageLookedFor = -1
    var pageWaiters: [TaskID: (PageContext?) -> Void] = [:]
    var checkWaiters: [TaskID: (Egress.Verdict) -> Void] = [:]
    var launchesWithheld = Set<Int>()
    var launchesHeld: [Int: [() -> Void]] = [:]
    var replyWithPage: (input: String, full: PromptText)?
    var modelWarmedFor: String?
    private var agentMessages: (language: String, terms: PlatformTerms, openedTerminal: String, secureInputTerminal: String)?
    var chatMessages: (language: String, messages: Composer.ChatMessages)?
    private var outputs: [SessionOutput] = []
    private var depth = 0
    private var turn = 0
    private var aiAllowedRead: (turn: Int, app: String?, allowed: Bool)?
    private var traceBefore = TraceState()

    public init(composer: Composer = Composer(), services: SessionServices, deliver: @escaping @Sendable (SessionEvent) -> Void) {
        self.composer = composer
        self.services = services
        tasks = SessionTasks(deliver: deliver)
        composer.secureInputActive = { [weak self] in self?.nothingLeavesDevice() ?? false }
        composer.readSelection = { [weak self] in self?.readSelection() }
        composer.characterBeforeCaret = { [weak self] in self?.characterBeforeCaret() }
        composer.aiRefusal = { [weak self] in self?.aiRefusal() }
        connectEgress()
        composer.readFieldText = { [weak self] in self?.readFieldText() }
        connectFrontContext()
        connectReport()
        composer.finishesSuggestionPrefix = { [weak self] typed in self?.suggestionsPrefixFinished(by: typed) ?? false }
        composer.typedIntoField = { [weak self] typed in self?.countTyped(typed) }
        composer.holdsCodeWord = { [weak self] in self?.codeHoldsTheWord() ?? false }
        composer.instantResults = { [weak self] query in
            guard let services = self?.services else { return [] }
            return services.instantResults(query, services.loadOpenHistory())
        }
        composer.appInUse = { [weak self] in self?.app }
        composer.aiAllowed = { [weak self] in self.map { $0.aiAllowedNow(in: $0.app) } ?? true }
        composer.parseReminder = { [weak self] text in self?.services.parseReminder(text) }
        composer.selectionFollows = { [weak self] in self?.selectionFollowsKey() ?? false }
        composer.instantRecipients = { [weak self] query in
            guard let self, let contacts = services.cachedContacts() else { return nil }
            let found = RecipientSearch.results(query, contacts: contacts, recent: services.loadRecentHandles())
            return (found, SessionTasks.recipientNote(found, query: query, contacts: contacts, language: UIText.language))
        }
    }

    public func handle(_ event: SessionEvent) -> SessionResponse {
        var handled = true
        let outputs = collect {
            defer {
                if case .key = event {} else { autocompleteSettle() }
            }
            switch event.bounded {
            case let .key(key, context):
                keptDraftTypedIn(context)
                handled = self.key(key, context)
            case let .modifiers(change, context):
                keptDraftBeforeModifiers(change, context)
                handled = modifiers(change, context)
            case let .focus(info):
                focusing(info) { focus(info) }
            case .blur:
                blurred()
                learnTypedInEnglish(englishModeWords.leftField())
                let unwritten = services.unwrittenRemovals?()
                takeRemovedCandidates(services.loadSettings().removedCandidates, unwritten: unwritten)
                releasePage()
                fieldLeft()
                lastTyped.blurred(app: field.app, keeping: services.staleAfterBackspace(field.app))
            case .commit, .cancel, .pointerDown:
                leftByCommitCancelOrClick(event)
            case let .pick(row):
                if rowPicked(row) { return }
                let rows = panelModel().rows
                guard rows.indices.contains(row), let choice = rows[row].choice else { return }
                pickClicked(choice)
            case let .delete(row):
                guard !clipboard.shown, !suggesting.shown else { return }
                let rows = panelModel().rows
                guard rows.indices.contains(row), let choice = rows[row].choice else { return }
                perform(composer.deleteClicked(choice))
                lastTyped.forget()
            case let .handoff(digit): perform(composer.handOff(digit: digit))
            case let .placeCaret(index): perform(composer.placeCaret(atIndex: index))
            case let .selectText(selected): textSelected(selected)
            case let .scroll(steps):
                panelWheelAt = services.uptime()
                guard steps != 0 else { return }
                if clipboardScroll(steps) || suggestionsScroll(steps) { return }
                perform(composer.wheel(by: steps))
            case let .clipboard(content, id):
                let content = secureInputActive() ? ClipboardContent.none : content
                if id < 0 { clipboardRead(content, id: id) } else { perform(composer.pasted(content, id: id)); lastTyped.forget() }
            case .clipboardHistoryChanged: clipboardHistoryChanged()
            case let .field(context, id, focus): fieldRead(context, id: id, focus: focus)
            case let .passwordField(told, focus): passwordFieldTold(told, focus: focus)
            case let .beforeRun(text, id, focus): beforeRunRead(text, id: id, focus: focus)
            case let .caretOffset(offset, id, focus): caretOffsetTold(offset, id: id, focus: focus)
            case let .conversation(read, focus): conversationRead(read, focus: focus)
            case let .selection(selected, id):
                guard id == selectionReading, composer.selectionPending else { return }
                selectionReading = nil
                perform(composer.selectionRead(usable(selected)))
            case let .task(id, update):
                guard tasks.isCurrent(id) else { return }
                received(update, from: id)
            case let .timer(id):
                timer(id)
            case let .voice(update):
                voiceHeard(update)
            case .configChanged:
                settings(app: nil)
                suggestionsSettingsChanged()
            case let .ghostNotShown(text):
                autocompleteNotShown(text)
            case .close:
                closedKeptDraftAndAutocomplete()
                clipboardLeft()
                suggestionsLeft()
                learnTypedInEnglish(englishModeWords.leftField())
                tasks.close()
                composer.forgetRecentLive()
                noticeToken += 1
                dropEngine()
                fieldLeft()
            }
        }
        return SessionResponse(handled: handled, outputs: traced(event, traceBefore, outputs))
    }

    public func apply(_ effects: [Composer.Effect]) -> [SessionOutput] {
        collect {
            perform(effects)
            autocompleteSettle()
        }
    }

    func collect(_ body: () -> Void) -> [SessionOutput] {
        if depth == 0 { (turn, traceBefore) = (turn &+ 1, traceState) }
        depth += 1
        body()
        depth -= 1
        guard depth == 0 else { return [] }
        followPreedit()
        defer { outputs = [] }
        return outputs
    }

    func emit(_ output: SessionOutput) {
        var output = output
        if case let .panel(model) = output {
            output = .panel(panelTold(withPreedit(model)))
        }
        outputs.append(output)
        autocompleteFollow(output)
    }

    var app: String? { currentField.app }
    var terminal: Bool { currentField.terminal }
    var fieldTextStaysHere: Bool { currentField.textStaysHere }

    func intoField(_ text: String) -> String {
        guard terminal, Composer.actsInTerminal(text) else { return text }
        guard services.pastesInTerminal() else { return Composer.oneLine(text) }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    public func secureInputActive() -> Bool { field.secure || secureKey || services.secureInputActive() }

    private func focus(_ info: FieldInfo) {
        learnTypedInEnglish(englishModeWords.leftField())
        lastTyped.focused(app: info.app, at: ProcessInfo.processInfo.systemUptime)
        fieldText = nil
        fieldSession += 1
        field = info
        passwordFieldFocused()
        tasks.reopen()
        composer.forgetRecentLive()
        clipboardForget()
        ensureLevelOne()
        settings(app: info.app)
        learningFocused()
        composer.pastesIntoDraft = !info.terminal
        composer.appTakesKeysAfterInsert = composer.pastesIntoDraft
        autocompleteFocused()
        suggestionsFocused()
    }

    public func tellBuiltinRenames() -> [SessionOutput] {
        collect {
            if let notice = services.takeRenameNotice(composer.messages.reply) { say(notice, long: true) }
        }
    }

    public func ensureEngine() -> [SessionOutput] { collect { ensureLevelOne() } }

    public func dropEngine() {
        composer.engine = nil
        engine = nil
        englishWords = nil
        selectedSchema = nil
    }

    private func ensureLevelOne() {
        if let engine, services.engineIsValid(engine) {
            if englishWords == nil, !composer.isComposing, composer.primaryEngine === engine, services.englishDictionary() != nil {
                composer.engine = levelOneEngine(engine)
                settings(app: nil)
            }
            return
        }
        switch services.levelOne() {
        case let .engine(fresh):
            engine = fresh
            selectedSchema = nil
            composer.pinyinScheme = .full
            composer.engine = levelOneEngine(fresh)
            appliedDefaultInput = nil
            settings(app: nil)
        case .starting:
            dropEngine()
        case .none:
            engine = nil
            englishWords = nil
            selectedSchema = nil
            if !(composer.primaryEngine is LatinEngine) {
                composer.engine = LatinEngine()
                appliedDefaultInput = nil
                settings(app: nil)
            }
        }
    }

    private func levelOneEngine(_ fresh: PinyinEngine) -> PinyinEngine {
        guard let dictionary = services.englishDictionary() else {
            englishWords = nil
            return fresh
        }
        let mixed = EnglishWordsEngine(base: fresh, dictionary: dictionary)
        mixed.rawCommitted = { [weak self] in self?.learnEnglishWord($0) }
        englishWords = mixed
        englishWordsMadeOf = nil
        englishModeWords = EnglishModeWords()
        return mixed
    }

    private func learnEnglishWord(_ typed: String) {
        guard let englishWords,
              EnglishWords.learns(typed, in: FieldInfo(app: app, terminal: terminal, secure: field.secure),
                                  secureInput: fieldIsPrivate(unknown: true, untold: true), config: services.loadSettings,
                                  known: englishWords.keys, dictionary: englishWords.dictionary,
                                  removed: englishWords.removedKeys, typedOnce: services.englishTypedOnce) else { return }
        if learned(typed, englishWords) { log.notice("learned an English word (\(typed.count) letters)") }
    }

    private func learnTypedInEnglish(_ words: [String]) {
        for typed in words {
            if suggestionsKeepFromLearning(typed) { continue }
            guard let englishWords,
                  EnglishWords.learnsTypedInEnglish(typed, in: FieldInfo(app: app, terminal: terminal, secure: field.secure),
                                                    secureInput: fieldIsPrivate(unknown: true, untold: true),
                                                    config: services.loadSettings,
                                                    known: englishWords.keys, dictionary: englishWords.dictionary,
                                                    removed: englishWords.removedKeys,
                                                    typedOnce: services.englishTypedOnce) else { continue }
            guard learned(typed, englishWords) else { continue }
            log.notice("learned an English word typed in English mode (\(typed.count) letters)")
        }
    }

    private func learningAsksPasswordField(for key: KeyEvent, in field: FieldInfo) -> Bool {
        guard passwordField == nil, passwordFieldAsked != fieldSession, englishWords != nil,
              key.printableText?.contains(where: { $0.isASCII && $0.isLetter }) == true else { return false }
        return EnglishWords.mayLearn(in: FieldInfo(app: field.app, terminal: field.terminal, secure: self.field.secure),
                                     secureInput: secureInputActive(), config: services.loadSettings)
    }

    private var typesEnglishStraightIn: Bool {
        englishWords != nil && !composer.isComposing && composer.inputLanguage == .english && !composer.coding
    }

    private func followEnglishTyping(_ key: KeyEvent, english: Bool, passedOn: Bool) {
        guard englishWords != nil, !fieldTextStaysHere else { return }
        let now = ProcessInfo.processInfo.systemUptime, since = pointerUsedSince(now: now)
        learnTypedInEnglish(passedOn ? englishModeWords.typed(key, english: english, at: now, pointerUsedSince: since)
                                     : englishModeWords.inputMethodTook(inserting: nil, at: now, pointerUsedSince: since))
    }

    func followEnglishInserted(_ text: String) {
        guard englishWords != nil, !fieldTextStaysHere else { return }
        let now = ProcessInfo.processInfo.systemUptime
        learnTypedInEnglish(englishModeWords.inputMethodTook(inserting: text, at: now, pointerUsedSince: pointerUsedSince(now: now)))
    }

    private func pointerUsedSince(now: TimeInterval) -> (TimeInterval) -> Bool {
        { self.caretMayHaveMoved(within: now - $0) }
    }

    func caretMayHaveMoved(within seconds: TimeInterval) -> Bool {
        services.buttonUsedWithin?(seconds) == true
            || services.pointerUsedWithin(panelWheelAt.map { min(seconds, services.uptime() - $0) } ?? seconds)
    }

    public func applySettings(app: String? = nil) -> [SessionOutput] { collect { settings(app: app) } }

    private func settings(app: String?) {
        let unwritten = services.unwrittenRemovals?()
        let config = services.loadSettings()
        let valid = services.suggestions.settingsValid()
        if valid { services.autocomplete.saw(switch: config.autocomplete) }
        autocompleteTakeSettings(config)
        let app = app ?? self.app
        composer.voiceEnabled = Features.voiceInput && config.voiceInput && services.voiceSupported()
        composer.actionKey = config.actionKey
        composer.commandTrigger = config.commandTrigger
        UIText.commandTrigger = config.commandTrigger
        composer.typesResults = config.applying(app: app).typeOut
        (composer.horizontalCandidates, composer.textReplacements) = (config.candidateLayout == .horizontal, config.textReplacements ? services.textReplacements : { [:] })
        if let englishWords {
            englishWords.fuzzyPinyin = config.fuzzyPinyin
            let jargon = services.jargon(config)
            let madeOf = EnglishWordsEngine.Words.madeOf(config, jargon: jargon)
            if madeOf != englishWordsMadeOf {
                englishWordsMadeOf = madeOf
                englishWords.made = EnglishWordsEngine.Words.ahead(for: madeOf) ?? EnglishWordsEngine.Words(EnglishWords.offered(config, jargon: jargon))
            }
        }
        takeRemovedCandidates(config.removedCandidates, unwritten: unwritten)
        selectPinyinScheme(config)
        if valid { learnHeldEnglishWords(config) }
        composer.outputLanguages = config.outputLanguages
        (composer.chineseCharacters, composer.shapeCode) = (config.typedChinese, config.typedShapeCode)
        (composer.provider, composer.aiSeesImages) = (config.provider, { [seesImages = config.questionsSeeImages] in seesImages })
        let fallback = services
        composer.issueDiagnostics = { [weak self] in
            let services = self?.services ?? fallback
            let config = services.loadSettings()
            return services.issueDiagnostics(config, services.plugins(false).count, services.loadExtensions(config, false).commands.count)
        }
        (typeOutRate, typeOutVaries, typeOutMistakes) = (config.typeOutRate, config.typeOutVaries, config.typeOutMistakes)
        applyAgent(config)
        setCommandList(catalog.catalog(config, plugins: pluginsRescanned(), index: services.loadExtensions(config, true)).commands,
                       recheck: true)
        UIText.choice = config.uiLanguage
        composer.messages = .make(language: UIText.language, terms: terms)
        (agentMessages, chatMessages) = (nil, nil)
        composer.messages.startedInBackground = composer.messages.startedInBackground
            .replacingOccurrences(of: "@", with: config.commandTrigger)
        composer.messages.codeNotRun = composer.messages.codeNotRun
            .replacingOccurrences(of: "@", with: config.commandTrigger)
        composer.messages.actionKeyName = UIText.words.name(config.actionKey, terms: terms)
        let notes = services.noteDestination(config.notes)
        UIText.noteDestinationName = notes.name
        composer.noteLeavesDevice = notes.leavesDevice
        if let folder = notes as? MarkdownFolderDestination { tasks.nameFolder(folder, settings: config.notes) }
        composer.translateModeMessages = .make(language: UIText.language, terms: terms)
        nameAgent()
        applyChatSettings(config)
        composer.hangulTables = services.hangulTables()
        composer.hindiTables = services.hindiTables()
        let languages = services.usableLanguages(config.inputLanguages)
        let code = codePack(config)
        let leftCode = composer.coding && code == nil
        if leftCode { perform(composer.endCodeWord()) }
        composer.inputLanguages = languages
        composer.hasCode = code != nil
        composer.messages.codeMode = SessionText.inputName(.code, language: UIText.language,
                                                           coding: config.codingLanguage.map { CodingLanguagePack.title(of: $0) })
        let defaultInput = config.startingInput(in: app, among: languages, code: code != nil, learned: services.learned.startingInput(in: app))
        let onlyOne = languages.count == 1 && code == nil
        if appliedDefaultInput != defaultInput || onlyOne || leftCode, composer.engine != nil, !composer.isComposing {
            composer.setInput(defaultInput)
            appliedDefaultInput = defaultInput
            learningApplied()
        }
        emit(.keyboardLayout)
    }

    private func selectPinyinScheme(_ config: Config) {
        let scheme = config.typedPinyin
        guard let engine, scheme.schema != selectedSchema, !composer.isComposing else { return }
        selectedSchema = scheme.schema
        if (englishWords ?? engine).selectSchema(scheme.schema) {
            composer.pinyinScheme = scheme
        } else if scheme != .full {
            log.notice("level one can't type with \(scheme.schema) yet: it types as before")
        }
    }

    func codePack(_ config: Config) -> CodingLanguagePack? {
        guard let language = config.codingLanguage else { return nil }
        return services.suggestions.codingPacks().first { $0.language == language }
    }

    private func takeRemovedCandidates(_ listed: [String], unwritten: [String]?) {
        if let list = removedCandidates.taking(listed, unwritten: unwritten) { composer.removedCandidates = list }
    }

    private var terms: PlatformTerms {
        var terms = Platform.current.terms
        terms.roles = composer.modifierRoles
        return terms
    }

    private func applyAgent(_ config: Config) {
        agent = config.agent
        agentCommand = config.agentCommand
        agentPageContext = config.agentPageContext
        composer.claudeInBackground = config.claudeInBackground && config.agent.supportsBackground
        UIText.agentName = config.agent.displayName(custom: config.agentCommand)
        nameAgent()
    }

    private func nameAgent() {
        let base = agentBaseMessages()
        composer.messages.openedTerminal = base.openedTerminal.replacingOccurrences(of: "Claude Code", with: UIText.agentName)
        composer.messages.secureInputTerminal = base.secureInputTerminal.replacingOccurrences(of: "Claude Code", with: UIText.agentName)
        composer.messages.agentNames = AgentKind.custom.program(custom: agentCommand) == nil
            ? [:] : [.custom: AgentKind.custom.displayName(custom: agentCommand)]
    }

    private func agentBaseMessages() -> (openedTerminal: String, secureInputTerminal: String) {
        let (language, terms) = (UIText.language, terms)
        if let made = agentMessages, made.language == language, made.terms == terms {
            return (made.openedTerminal, made.secureInputTerminal)
        }
        let base = Composer.Messages.make(language: language, terms: terms)
        agentMessages = (language, terms, base.openedTerminal, base.secureInputTerminal)
        return (base.openedTerminal, base.secureInputTerminal)
    }

    private func pluginsRescanned() -> [InstalledPlugin] {
        guard let rescan = services.rescanPlugins else { return services.plugins(true) }
        if pluginsRescannedIn != fieldSession {
            pluginsRescannedIn = fieldSession
            let post = tasks.poster()
            rescan { post(.pluginsScanned) }
        }
        pluginsTaken = services.plugins(false)
        return pluginsTaken
    }

    private func pluginsScanned() {
        let plugins = services.plugins(false)
        guard plugins != pluginsTaken else { return }
        pluginsTaken = plugins
        takeChangedCommands()
        log.notice("plugins looked for again: \(plugins.count)")
        suggestionsSettingsChanged()
    }

    public func commandsChanged() -> [SessionOutput] {
        collect { takeChangedCommands() }
    }

    private func takeChangedCommands() {
        let listOpen = composer.oneAt != nil || composer.paletteQuery != nil
        guard !composer.isComposing || listOpen else { return }
        let config = services.loadSettings()
        let (commands, changed) = catalog.catalog(config, plugins: services.plugins(false), index: services.loadExtensions(config, false))
        guard changed else { return }
        setCommandList(commands, recheck: false)
        if listOpen { showPanel() }
    }

    private var agentChanged: Bool { [agent.rawValue] + agentCommand != checkedAgent }

    public func setCommands(_ commands: [Command], recheck: Bool = false) -> [SessionOutput] {
        collect { setCommandList(commands, recheck: recheck) }
    }

    private func setCommandList(_ commands: [Command], recheck: Bool) {
        composer.commands = commands.filter { !missingCommands.contains($0.name) }
        let checkedFor = [agent.rawValue] + agentCommand
        guard recheck || commands != checkedCommands || checkedFor != checkedAgent else { return }
        checkedCommands = commands
        checkedAgent = checkedFor
        programCheck += 1
        let needed = commands.compactMap { command -> (name: String, program: String)? in
            command == .agent ? (command.name, command.program(agent: agent, custom: agentCommand) ?? "")
                : command.program.map { (command.name, $0) }
        }
        tasks.checkPrograms(needed, check: programCheck, installed: services.programInstalled)
    }

    private func programsChecked(missing: Set<String>, check: Int) {
        guard programCheck == check else { return }
        if !missing.isEmpty { log.notice("commands hidden, their program isn't installed: \(missing.count)") }
        missingCommands = missing
        if composer.isComposing {
            missingCheckWaiting = true
        } else {
            composer.commands = checkedCommands.filter { !missing.contains($0.name) }
        }
    }

    public func fieldWants(for key: KeyEvent, given context: FieldContext) -> FieldContext.Parts {
        var wants: FieldContext.Parts = [.secure]
        guard context.read.contains(.secure), !context.secure, !field.secure else { return wants }
        if suggestionsWantPasswordField() { wants.insert(.passwordField) }
        if composer.draftInPanel, selectionReported != nil { wants.insert(.selectedRange) }
        let config = services.loadSettings(), mayRead = fieldMayBeRead(given: context)
        if key.printableText == config.commandTrigger, !composer.isLevelTwo, composer.draft.isEmpty, let engine = composer.engine,
           !engine.snapshot().isComposing {
            let staysHere = (context.field ?? field).textStaysHere
            let range = mayRead || selectionRangeMayBeRead(given: context)
            if !staysHere { wants.formUnion(range ? [.beforeCaret, .selectedRange] : .beforeCaret) }
            if passwordField(for: context) == nil { wants.insert(.passwordField) }
            let notAtStart = context.read.contains(.beforeCaret) && !Composer.opensList(after: characterBeforeCaret(in: context, key: key))
            if !wants.contains(.beforeCaret) || context.read.contains(.beforeCaret), !notAtStart, !staysHere,
               usesSelection(in: (context.field ?? field).app, config: config), mayRead {
                wants.formUnion([.selection, .selectedRange])
            }
        }
        if composer.draftCommand == .reply, !(context.field ?? field).textStaysHere,
           key.key == .enter || key.key == .keypadEnter || key.key == .space || composer.isActionKey(key) {
            wants.formUnion(mayRead ? .text : passwordField(for: context) == nil ? .passwordField : [])
        }
        wants.formUnion(digitPunctuationWants(for: key, context: context))
        if !composesBesidesCodeWord { wants.formUnion(suggestionsFieldWants(for: key)) }
        return wants
    }

    func keyHandedOn(_ event: KeyEvent, _ context: FieldContext) -> Bool {
        let start = outputs.count
        let taken = key(event, context)
        outputs.replaceSubrange(start..., with: outputs[start...].filter { $0 != .rowByKey && $0 != .rowsTookKey })
        return taken
    }

    private func key(_ event: KeyEvent, _ context: FieldContext) -> Bool {
        keyContext = context
        defer { keyContext = nil; keyBeingHandled = nil }
        prepareKeyField(context)
        lastTypedBeforeKey(context)
        if context.secure || field.secure {
            secureKey = true
            defer { secureKey = false }
            perform(composer.secureInputTookKey(event))
            autocompleteLeft(.unseen)
            if composer.isComposing {
                let ended = composer.passwordFieldTakesOver()
                perform(ended)
                if ended.contains(where: { if case .notice = $0 { return true } else { return false } }) { secureNoticeShown = true }
            }
            if !secureNoticeShown, !event.characters.isEmpty, event.modifiers.isDisjoint(with: [.command, .control]) {
                secureNoticeShown = true
                perform([.notice(composer.messages.secureInputPaused)])
            }
            lastTyped.forget()
            englishModeWords = EnglishModeWords()
            clipboardHide()
            suggestionsSecure()
            return false
        }
        secureNoticeShown = false
        if learningAsksPasswordField(for: event, in: context.field ?? field) { askPasswordField() }
        performBeforeKey(composer.settleSelectionRead(before: event) + composer.voiceEnded(before: event))
        if let taken = autocompleteBeforeKey(event) { return taken }
        if let taken = clipboardTakesKey(event, context) { return taken }
        if let taken = suggestionsBeforeKey(event, context) { return taken }
        ensureLevelOne()
        if !composer.isComposing {
            let config = services.loadSettings()
            composer.commandTrigger = config.commandTrigger
            UIText.commandTrigger = config.commandTrigger
            let (commands, changed) = catalog.catalog(config, plugins: services.plugins(false), index: services.loadExtensions(config, false))
            applyAgent(config)
            if changed || agentChanged && !checkedCommands.isEmpty {
                setCommandList(changed ? commands : checkedCommands, recheck: false)
            } else if missingCheckWaiting {
                composer.commands = checkedCommands.filter { !missingCommands.contains($0.name) }
            }
            missingCheckWaiting = false
            composer.commandUsage = services.loadCommandUsage()
            selectPinyinScheme(config)
            composer.remembersQuestions = config.rememberQuestions
            applyChatSettings(config)
            composer.questionHistory = services.loadQuestionHistory()
        }
        if composer.pendingAccent == nil { deadKeys.reset() }
        let key = deadKeys.compose(event, in: services.keyTranslator())
        if composer.draftInPanel, let reported = selectionReported, context.read.contains(.selectedRange),
           !SessionText.selectionUnchanged(context.selectedRange, reported: reported, in: context.field ?? keyField ?? field) {
            log.notice("the selection changed while a command was written on it: given up")
            perform(composer.selectionMoved())
        }
        let learned = learningTyped(event)
        keyBeingHandled = key
        let english = typesEnglishStraightIn
        let held = composer.codeWord ?? ""
        let pending = composer.selectionPending
        var response = handleKeyDownDrawingChatSelection(key)
        if composer.selectionPending, !pending {
            selectionReads += 1
            selectionReading = selectionReads
            emit(.readSelection(id: selectionReads))
        }
        if composer.pendingAccent == nil { deadKeys.reset() }
        passwordFieldRefusal = nil
        let told = performAnswer(response.effects)
        if let refusal = passwordFieldRefusal {
            passwordFieldRefusal = nil
            let typed = composer.commitAsTyped()
            perform(typed)
            say(refusal)
            response = Composer.Response(effects: response.effects + typed, handled: false)
        }
        followEnglishTyping(key, english: english, passedOn: !response.handled)
        if !response.handled, engine != nil, let typed = key.printableText { countTyped(typed) }
        lastTypedAnswered(key, response, told: told)
        let put = response.effects.compactMap { effect -> String? in
            switch effect {
            case let .commit(text), let .commitAfterKey(text): return intoField(text)
            default: return nil
            }
        }.joined() + (response.handled ? "" : key.printableText ?? "")
        followKey(key, handled: response.handled, inserted: put, held: held, context: context)
        if let learned { say(learned, long: true) }
        return response.handled
    }

    private func modifiers(_ change: ModifierChange, _ context: FieldContext) -> Bool {
        prepareKeyField(context)
        guard !(context.secure || field.secure) else {
            modifiersInSecureInput(change)
            return false
        }
        ensureLevelOne()
        let settings = services.loadSettings(), switchKey = settings.switchKey, shown = clipboard.shown
        (composer.shiftTapSwitches, composer.shapeCode, composer.voiceKeys.heldOff) = (switchKey == .shift, shown ? nil : settings.typedShapeCode, shown)
        suggestionsModifiers(change)
        let late = change.late, pointerUsed = services.pointerUsedWithin
        let keyPressed = services.keyPressedWithin, moved = services.pointerMovedWithin
        composer.pointerUsedWithin = { pointerUsed($0 + late) }
        composer.keyPressedWithin = { keyPressed($0 + late) }
        composer.pointerMovedWithin = { moved($0 + late) }
        composer.fnKeyAction = services.fnKeyAction
        keyContext = context
        let before = composer.input
        perform(composer.handleFlagsChanged(key: change.key, modifiers: change.modifiers, timestamp: change.timestamp))
        if switchKey == .capsLock, capsLockPressed(change) {
            perform(composer.shiftTapped())
            emit(.platform(.setCapsLock(false)))
        }
        keyContext = nil
        learningSwitched(from: before)
        return composer.tookModifierChange
    }

    func aiAllowedNow(in app: String?) -> Bool {
        if let read = aiAllowedRead, read.turn == turn, read.app == app { return read.allowed }
        let allowed = services.loadSettings().allowsAI(in: app)
        aiAllowedRead = (turn, app, allowed)
        return allowed
    }

    func usesSelection(in app: String?, config: Config) -> Bool {
        config.useSelection && !(app.map(services.learned.selectionOff) ?? false)
    }

    private func readSelection() -> Composer.Selection? {
        guard let context = keyContext, selectionMayBeReadAfterKey() else { return nil }
        guard context.read.contains(.selection), let selection = context.selection, selectionMayBeRead() else {
            if selectionFollowsKey() { selectionReported = .some(context.read.contains(.selectedRange) ? context.selectedRange : nil) }
            return nil
        }
        selectionReported = .some(context.read.contains(.selectedRange) ? context.selectedRange : selection.range)
        return selection
    }

    private func aiRefusal() -> String? {
        guard !services.loadSettings().allowsAI(in: app) else { return nil }
        log.notice("AI command refused: no AI in this app")
        return Self.aiRefusal
    }

    public static var aiRefusal: String {
        Platform.current.terms.device == .mac
            ? tr("这个 App 里关了 AI，没有发给 AI（设置 →「更多设置」→「隐私」）", "AI is off in this app: nothing was sent (Settings → More Settings → Privacy)")
            : tr("这个 App 里关了 AI，没有发给 AI（设置 → 按 App 设置）", "AI is off in this app: nothing was sent (Settings → Apps)")
    }

    var noTranslationTargetText: String {
        let (enter, page) = (terms.enter, terms.device == .mac ? tr("常用", "Common") : tr("翻译与改写", "Translate & Rewrite"))
        return tr("还没有要翻译成的语言：按 \(enter) 打开设置 →「\(page)」加一种", "No language to translate into yet: \(enter) opens Settings → \(page) to add one")
    }

    func perform(_ effects: [Composer.Effect]) {
        defer {
            wakePageIfAgent()
            warmModelAhead()
            prewarmQuestionSession()
            if !composer.isComposing { replyWithPage = nil }
        }
        for effect in effects {
            switch effect {
            case .updateMarkedText:
                break
            case let .inputLanguageChanged(language):
                emit(.keyboardLayout)
                if language != .english || composer.coding, englishWords != nil {
                    let now = ProcessInfo.processInfo.systemUptime
                    learnTypedInEnglish(englishModeWords.leftEnglish(at: now, pointerUsedSince: pointerUsedSince(now: now)))
                }
                if suggesting.shown { suggestionsUpdate() }
            case let .commit(text):
                let text = intoField(text)
                emit(.commit(text))
                lastInserted = text
                lastTyped.committed(text, at: ProcessInfo.processInfo.systemUptime)
                followEnglishInserted(text)
            case let .commitAfterKey(text):
                let text = intoField(text)
                emit(.commitAfterKey(text))
                lastTyped.committed(text, at: ProcessInfo.processInfo.systemUptime)
                followEnglishInserted(text)
            case let .replaceSelection(text, selection):
                if let (rest, end) = SessionText.afterSelection(text, selection).map({ ($0.text, $0.at) }) {
                    emit(.replace(rest, range: end..<end))
                    log.notice("inserted after the selection (\(rest.count) characters)")
                } else {
                    emit(.replace(text, range: selection.range))
                    log.notice("selection replaced (\(selection.range == nil ? "what is selected" : "its range"), \(text.count) characters)")
                }
                lastInserted = text
                lastTyped.forget(sessionText: true)
                followEnglishInserted(text)
            case let .typeOut(text):
                let text = intoField(text)
                emit(.typeOut(text))
                lastInserted = nil
                lastTyped.committed(text, at: ProcessInfo.processInfo.systemUptime)
                followEnglishInserted(text)
            case let .moveCaret(back):
                emit(.moveCaret(back: back, after: lastInserted))
                lastTyped.forget()
            case let .startConversion(input, id):
                if refusedForSecureInput(id: id) { break }
                startConversion(input, id: id, command: composer.activeCommand?.kind == .convert ? composer.activeCommand : nil)
            case let .startCommand(command, input, id):
                if refusedForSecureInput(id: id) { break }
                if command == .reply, composer.replyTakesPage { startReplyWithPage(input, id: id, command: command); break }
                startConversion(input, escapedLayers: composer.escapedLayers(for: input), id: id, command: command,
                                conversation: conversation(of: command))
            case let .startRefine(refinement, id):
                if refusedForSecureInput(id: id) { break }
                startRefine(refinement, id: id)
            case let .reask(command, input, id):
                if refusedForSecureInput(id: id) { break }
                startConversion(input, escapedLayers: composer.escapedLayers(for: input), id: id, command: command, fresh: true,
                                conversation: conversation(of: command))
            case let .startPlan(outer, plan, id):
                if refusedForSecureInput(id: id, running: true) { break }
                if outer == .reply, composer.replyTakesPage { startReplyPlanWithPage(outer: outer, plan: plan, id: id); break }
                startConversion("", id: id, command: outer, plan: plan, conversation: outer.flatMap(conversation(of:)))
            case let .startRun(command, input, id):
                if refusedForSecureInput(id: id, running: true) { break }
                startConversion(input, id: id, command: command)
            case let .startScript(command, arguments, query, id, action):
                if refusedForSecureInput(id: id, running: true) { break }
                startScript(command, arguments: arguments, query: query, id: id, action: action)
            case let .startBackgroundScript(command, arguments, query):
                startInBackground(command, arguments: arguments, query: query)
            case let .detachScript(id):
                runAnswered(id, fromCache: false)
                if let run = scriptRun, run.request == id {
                    services.detachScript(run.run)
                    tasks.cancel(.script)
                }
                scriptRun = nil
            case .refreshList:
                scheduleListRun(now: true)
            case let .search(query, id):
                tasks.search(query, id: id, history: services.loadOpenHistory(), with: services.searchFiles)
            case let .open(path):
                if let agent = SearchResult(name: "", path: path).agentID {
                    emit(.openAgent(agent))
                    break
                }
                log.notice("opening an @open result")
                emit(.open(path))
                if SearchResult(name: "", path: path).webURL == nil { services.recordOpen(path) }
            case let .openLink(url):
                log.notice("link command: opening \(url.isFileURL ? "a file" : url.host ?? "-")")
                emit(.open(url.isFileURL ? url.path : url.absoluteString))
            case let .startBackgroundAgent(prompt):
                runAgent(prompt, inBackground: true)
            case .openSettings:
                emit(.openSettings(nil))
            case let .openSettingsAt(place):
                emit(.openSettings(place))
            case let .listAgents(id):
                if let last = services.lastAgents(), !last.isEmpty {
                    perform(composer.receiveSearch(SessionTasks.agentRows(last), id: id, ahead: true))
                }
                tasks.listAgents(id: id, with: services.listAgents)
            case let .runInTerminal(prompt):
                runAgent(prompt, inBackground: false)
            case let .continueInClaudeCode(prompt): handOff(prompt, to: .claude)
            case let .continueInAgent(kind, prompt): handOff(prompt, to: kind)
            case let .continueInCodex(prompt): handOff(prompt, arguments: ChatHandoff.codexArguments, name: "codex")
            case let .continueClaudeSession(followUp): resumeSession(followUp)
            case let .commandUsed(name):
                services.saveCommandUsage(composer.commandUsage)
                countRun(name, in: effects)
            case let .candidateRemoved(text):
                removedCandidates.removed(text)
                services.removeCandidate(text)
                log.notice("removed a candidate (\(text.count) characters)")
            case let .rememberQuestion(entry):
                guard services.loadSettings().rememberQuestions, !nothingLeavesDevice() else { break }
                services.recordQuestion(entry)
            case let .launchInTerminal(argv): launchInTerminal(argv)
            case let .saveNote(text):
                saveToNotes(text)
            case let .previewReminder(input, id):
                perform(composer.receiveReminder(services.parseReminder(input), id: id))
            case let .startTranslateMode(input, session, id):
                if refusedForSecureInput(id: id) { break }
                tasks.cancel(.request)
                (lastElapsed, lastFromCache, lastHidden, lastShortened, lastNote, lastAnswer) = (nil, false, 0, false, nil, nil)
                log.notice("conversion \(id) started (Translate as You Type, \(input.count) chars, into \(session.target.code))")
                tasks.translate(input, session: session, id: id, in: place(generates: false), converter: services.converter)
            case let .addReminder(reminder, input):
                addToReminders(reminder, input: input)
            case let .copy(text): emit(.copy(text))
            case let .report(step): reportStep(step)
            case .copyWeekStatsImage:
                emit(.platform(.copyWeekStatsImage))
            case let .sendMessage(recipient, text, command):
                sendMessage(text, to: recipient, command: command)
            case let .readClipboard(id):
                emit(.readClipboard(id: id))
            case .recognizeText, .readFrontContext, .frontPause:
                readAttached(effect)
            case .cancelConversion:
                tasks.cancel(.request)
                if let run = scriptRun { services.cancelScript(run.run) }
                scriptRun = nil
                tasks.cancel(.script)
            case .showPanel:
                showPanel()
            case .hidePanel:
                emit(.panel(clipboardPanel()))
            case let .notice(text):
                say(text, long: text == composer.messages.noteNotSaved)
            case let .armVoice(delay):
                voiceArmToken += 1
                emit(.startTimer(.voiceHold(voiceArmToken), after: delay))
            case let .startVoice(id, language):
                voiceStarts(id: id, language: language)
            case let .stopVoice(id):
                emit(.platform(.stopVoice(id: id)))
            case let .cancelVoice(id):
                emit(.platform(.cancelVoice(id: id)))
            }
        }
        scheduleLiveSearch()
        scheduleOneAtFiles()
        scheduleRecipientSearch()
        scheduleListRun()
        refreshStatuses()
    }

    private func timer(_ id: TimerID) {
        switch id {
        case let .notice(token):
            guard token == noticeToken else { return }
            noticeExpired()
        case let .voiceHold(token):
            guard token == voiceArmToken else { return }
            perform(composer.voiceHoldElapsed(stillHeld: services.isVoiceKeyHeld(), now: services.uptime(), pointerMoved: services.pointerMovedWithin))
        case let .voiceSilence(id): voiceSilenceElapsed(id)
        case let .voiceLimit(id): voiceLimitReached(id)
        case let .autocomplete(token):
            autocompletePaused(token)
        case let .suggestions(timer):
            suggestionsTimer(timer)
        case let .autoLanguage(token):
            autoLanguageTimer(token)
        case let .reportDraft(id): reportDraftTimedOut(id)
        }
    }

    func refusedForSecureInput(id: Int, running: Bool = false, withheld: Bool = false) -> Bool {
        guard withheld || nothingLeavesDevice() else { return false }
        log.info("conversion \(id) not sent: secure input or a password field")
        let message = running
            ? tr("系统安全输入已开启（密码框或锁屏），没有运行命令",
                 "Secure input is on (a password field or the lock screen): the command was not run")
            : tr("系统安全输入已开启（密码框或锁屏），未发送给 AI",
                 "Secure input is on (a password field or the lock screen): nothing was sent to the AI")
        perform(composer.fail(message, id: id))
        if !secureInputActive(), !withheld { passwordFieldRefusal = message }
        return true
    }

    func startConversion(_ input: String, escapedLayers: [NSRange] = [], id: Int, command: Command? = nil, plan: CommandPlan? = nil,
                         fresh: Bool = false, replyPage: PromptText = PromptText(""), conversation: QuestionConversation? = nil) {
        tasks.cancel(.request)
        lastElapsed = nil
        lastFromCache = false
        lastHidden = 0
        lastShortened = false
        lastNote = nil
        lastAnswer = nil
        func logged(_ command: Command) -> String { command.custom == nil || command.plugin != nil ? command.name : "custom" }
        let inner = plan.map { ", inside: " + $0.inner.map { "@" + logged($0.command) }.joined(separator: " ") } ?? ""
        log.notice("conversion \(id) started (\(input.count) chars\(command.map { ", @\(logged($0))" } ?? "")\(inner))")
        if command?.preset == .translate, !SessionText.hasTranslationTarget(for: input, config: services.loadSettings()) {
            log.notice("conversion \(id): no language to translate into")
            perform(composer.fail(noTranslationTargetText, id: id, fixedIn: .translationLanguages))
            return
        }
        let request = SessionTasks.Request(input: input, escapedLayers: escapedLayers, command: command, plan: plan, fresh: fresh,
                                           replyPage: replyPage.text, replyPageEscapedLayers: replyPage.escapedLayers,
                                           replyContext: command == .reply ? composer.replyContext : nil, conversation: conversation, yourName: composer.yourNameForText)
        tasks.convert(request, id: id, in: place(generates: command?.kind == .generate), services: services)
    }

    private func place(generates: Bool) -> SessionTasks.Place {
        let terminal = self.terminal
        let config = services.loadSettings()
        return SessionTasks.Place(app: app, terminal: terminal, pastesInTerminal: terminal && generates && services.pastesInTerminal(),
                                  improveTranslates: config.improveTranslates, pluginLanguage: UIText.pluginLanguage,
                                  commandTrigger: config.commandTrigger)
    }

    private func startRefine(_ refinement: Refinement, id: Int) {
        tasks.cancel(.request)
        lastElapsed = nil
        lastFromCache = false
        lastShortened = false
        lastNote = nil
        lastAnswer = nil
        let step = composer.isQuestionChat ? "conversation round \(refinement.turns.count + 1)" : "refine, step \(refinement.turns.count)"
        log.notice("conversion \(id) started (\(step))")
        let target = refineTarget(for: refinement)
        tasks.refine(refinement, id: id, sent: target.sent, escapedLayers: target.escapedLayers,
                     in: place(generates: target.generates), converter: services.converter,
                     conversation: composer.isQuestionChat ? composer.questionConversation : nil, plugins: services.plugins(false).map(\.name))
    }

    private func conversation(of command: Command) -> QuestionConversation? {
        command == .question || command.isAICommand ? composer.questionConversation : nil
    }

    private func received(_ update: TaskUpdate, from id: TaskID) {
        switch update {
        case let .converted(update, request):
            runAnswered(request, fromCache: update.fromCache)
            lastHidden = update.hidden
            lastShortened = update.shortened
            lastNote = update.note
            lastAnswer = answer(of: update)
            if update.isFinal {
                lastElapsed = update.elapsed
                lastFromCache = update.fromCache
                log.notice("conversion \(request) done in \(String(format: "%.2f", update.elapsed))s cache=\(update.fromCache)")
            }
            perform(composer.receive(update.result, isFinal: update.isFinal, id: request))
        case let .failed(error, request):
            runFailed(request)
            if id.slot == .script, scriptRun?.request == request { scriptRun = nil }
            preparingScripts[request] = nil
            let message: String
            if let error = error as? DescribedError {
                message = error.message
            } else {
                log.error("conversion \(request) failed: \(errorKind(error))")
                message = UIText.describe(error)
            }
            perform(composer.fail(message, id: request))
        case let .searched(results, request):
            runAnswered(request, fromCache: false)
            perform(composer.receiveSearch(results, id: request))
        case let .environment(environment, request):
            startScript(request, environment: environment)
        case let .script(update, request):
            runAnswered(request, fromCache: false)
            if update.isFinal {
                lastElapsed = Date().timeIntervalSince(scriptStarted)
                if scriptRun?.request == request { scriptRun = nil }
            }
            perform(composer.receiveScript(update.output, isFinal: update.isFinal, id: request))
        case let .list(output, query):
            perform(composer.receiveList(output, for: query))
        case let .live(results, query):
            perform(composer.receiveLive(results, for: query))
        case let .liveSoFar(results, query):
            perform(composer.receiveLive(results, for: query, isFinal: false))
        case let .oneAtFiles(results, query):
            perform(composer.receiveOneAtFiles(results, for: query))
        case let .recipients(found, note, query):
            perform(composer.receiveRecipients(found, note: note, for: query))
        case let .page(context): pageRead(context, from: id)
        case let .checked(verdict): checkWaiters.removeValue(forKey: id)?(verdict)
        case let .notice(text):
            say(text)
        case let .agentStarted(page):
            say(composer.messages.startedInBackground + UIText.withPage(page))
        case let .agentFailed(message):
            say(message)
        case let .sent(recipient):
            services.saveRecentHandles(RecipientSearch.remember(recipient.handle, in: services.loadRecentHandles()))
            say(tr("已发送给 ", "Sent to ") + recipient.displayName)
        case let .saved(outcome):
            saved(outcome)
        case .recognized, .recognitionFailed, .front, .frontPaused:
            perform(attachedRead(update))
        case let .programs(missing, check):
            programsChecked(missing: missing, check: check)
        case let .noteFolderNamed(name, settings):
            guard UIText.noteDestinationName != name, services.loadSettings().notes == settings else { return }
            UIText.noteDestinationName = name
        case .statusEnded:
            guard composer.paletteQuery != nil else { return }
            perform([.showPanel])
        case let .suggested(update):
            autocompleteUpdate(update)
        case .completionsAnswered:
            suggestionsAnswered()
        case let .warmDue(head, target, focus):
            warmDue(head, target: target, focus: focus)
        case .pluginsScanned:
            pluginsScanned()
        case let .clipboardFiltered(rows, filter): clipboardFound(rows, filter: filter)
        case let .clipboardKeptImage(data, read): clipboardKeptImageRead(data, read: read)
        }
    }

    private func scriptContext(query: String) -> ScriptContext {
        ScriptContext(language: UIText.chinese ? "zh" : "en", inputLanguage: composer.inputLanguage.rawValue, app: field.app, query: query)
    }

    private func environmentMaker(_ command: ScriptCommand, query: String, status: Bool = false,
                                  action: Bool = false) -> @Sendable () async -> Result<[String: String], DescribedError> {
        let config = services.loadSettings()
        return SessionTasks.environmentMaker(command, bundle: services.loadExtensions(config, false).bundle(of: command), config: config,
                                             context: scriptContext(query: query), preferences: services.extensionPreferences,
                                             status: status, action: action)
    }

    private func startScript(_ command: Command, arguments: [String], query: String, id: Int, action: Bool) {
        guard let script = command.script else { return }
        if let run = scriptRun { services.cancelScript(run.run) }
        scriptRun = nil
        tasks.cancel(.script)
        lastElapsed = nil
        lastFromCache = false
        lastHidden = 0
        log.notice("conversion \(id) started (an extension, \(arguments.count) arguments)")
        preparingScripts[id] = (script, arguments)
        tasks.prepareScript(id: id, environment: environmentMaker(script, query: query, action: action))
    }

    private func startScript(_ id: Int, environment: [String: String]) {
        guard let (script, arguments) = preparingScripts.removeValue(forKey: id), composer.phase == .translating(id: id) else { return }
        scriptStarted = Date()
        let token = tasks.token(.script)
        let deliver = tasks.deliver
        let run = services.startScript(script, arguments, environment) { event in
            switch event {
            case let .update(update): deliver(.task(token, .script(update, request: id)))
            case let .failed(error): deliver(.task(token, .failed(error, request: id)))
            }
        }
        scriptRun = run.map { (id, $0) }
    }

    private func startInBackground(_ command: Command, arguments: [String], query: String) {
        guard let script = command.script else { return }
        guard !nothingLeavesDevice() else {
            say(tr("系统安全输入已开启（密码框或锁屏），没有运行命令",
                          "Secure input is on (a password field or the lock screen): the command was not run"))
            return
        }
        let post = tasks.poster()
        services.startScriptInBackground(script, arguments, environmentMaker(script, query: query)) { post(.notice($0)) }
    }

    private func scheduleListRun(now: Bool = false) {
        tasks.runList(composer.listQuery, command: composer.draftCommand, now: now, secureInput: nothingLeavesDevice()) { script, query in
            environmentMaker(script, query: query)
        }
    }

    private func refreshStatuses() {
        let listed: [Command]
        if composer.oneAt != nil {
            listed = composer.oneAtVisible.compactMap { if case let .command(command) = $0 { command } else { nil } }
        } else if composer.paletteQuery != nil {
            listed = Array(composer.paletteVisible)
        } else {
            return
        }
        let shown = listed.compactMap(\.script).filter(\.runsStatus)
        guard !shown.isEmpty, !nothingLeavesDevice() else { return }
        let config = services.loadSettings()
        let (index, context, preferences) = (services.loadExtensions(config, false), scriptContext(query: ""), services.extensionPreferences)
        let post = tasks.poster()
        services.refreshStatuses(shown, { command in
            let make = SessionTasks.environmentMaker(command, bundle: index.bundle(of: command), config: config, context: context,
                                                     preferences: preferences, status: true)
            guard case let .success(environment) = await make() else { return nil }
            return environment
        }, { post(.statusEnded) })
    }

    private func scheduleRecipientSearch() {
        let query = composer.recipientQuery.flatMap { services.cachedContacts() == nil ? $0 : nil }
        tasks.findRecipients(query, recent: services.loadRecentHandles, contacts: services.loadContacts)
    }

    private func scheduleOneAtFiles() {
        tasks.searchNamesAsTyped(composer.oneAtFileQuery, history: services.loadOpenHistory, with: services.searchFileNames)
    }

    private func scheduleLiveSearch() {
        tasks.searchAsTyped(composer.liveQuery, history: services.loadOpenHistory, with: services.searchFiles)
    }

    private func sendMessage(_ text: String, to recipient: Recipient, command: Command) {
        guard !nothingLeavesDevice() else {
            say(tr("系统安全输入已开启（密码框或锁屏），没有发送", "Secure input is on (a password field or the lock screen): nothing was sent"))
            return
        }
        log.notice("@\(command.name): sending (\(text.count) chars)")
        tasks.send(text, to: recipient, command: command, with: services.messageSender)
    }

    deinit {
        wokenPage?.release()
        services.suggestions.store.listen(ObjectIdentifier(self), nil)
    }

    private func saveToNotes(_ text: String) {
        let destination = services.noteDestination(services.loadSettings().notes)
        let name = destination.name
        if destination.leavesDevice, nothingLeavesDevice() {
            log.notice("@note: not sent to Notion while secure input is on")
            if let effects = composer.restoreDraft(.note, text: text) { perform(effects) } else { emit(.copy(text)) }
            say(composer.messages.secureInputNote)
            return
        }
        log.notice("@note: saving \(text.count) chars to \(String(describing: type(of: destination)))")
        let zhName = UIText.afterChineseWord(name)
        let progress = tr("正在存到\(zhName)…", "Saving to \(name)…")
        say(progress, lasting: Self.progressNoticeLimit)
        tasks.saveNote(NoteDraft(text: text), to: destination, progress: progress, fieldSession: fieldSession, saved: services.noteSaved,
                       needsTheUser: services.needsTheUser, errorKind: errorKinds)
    }

    private func addToReminders(_ reminder: ReminderDraft, input: String) {
        let kind = reminder.due == nil ? "no date" : reminder.hasTime ? "a time" : "a day"
        log.notice("@reminder: adding one with \(kind)")
        let progress = tr("正在加到提醒事项…", "Adding to Reminders…")
        say(progress, lasting: Self.progressNoticeLimit)
        tasks.addReminder(reminder, input: input, progress: progress, fieldSession: fieldSession, with: services.addReminder,
                          needsTheUser: services.needsTheUser, errorKind: errorKinds)
    }

    private var errorKinds: @Sendable (Error) -> String {
        let shell = services.errorKind
        return { shell($0) ?? Self.errorKind($0) }
    }

    public func panelModel() -> PanelModel {
        withPreedit(clipboardPanel() ?? suggestionsShownPanel() ?? panelPresenter().model(for: composer)) ?? PanelModel()
    }

    private func suggestionsShownPanel() -> PanelModel? {
        guard suggesting.shown && !composer.wantsPanel else { return nil }
        return suggestionsPanel()
    }

    func showPanel() {
        dropStaleChatSelection()
        emit(.panel(shownPanel()))
    }

    func shownPanel() -> PanelModel? {
        composer.wantsPanel || clipboard.shown ? panelModel() : suggestionsShownPanel()
    }

    public func showNotice(_ text: String, long: Bool = false, lasting: TimeInterval? = nil) -> [SessionOutput] {
        collect { say(text, long: long, lasting: lasting) }
    }

    func say(_ text: String, long: Bool = false, lasting: TimeInterval? = nil) {
        notice = text
        noticeToken += 1
        emit(.startTimer(.notice(noticeToken), after: lasting ?? SessionText.noticeDuration(text, long: long)))
        if let panel = shownPanel() {
            emit(.panel(panel))
        } else {
            emit(.notice(text))
        }
    }

    public func endNotice(_ text: String) -> [SessionOutput] {
        collect {
            guard notice == text else { return }
            noticeToken += 1
            noticeExpired()
        }
    }

    private func noticeExpired() {
        notice = nil
        showPanel()
    }
}
