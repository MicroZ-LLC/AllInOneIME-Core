import Foundation

public enum SettingsPlace: String, Equatable, Sendable {
    case translationLanguages
    case weekStats
}

public final class Composer {
    public enum Phase: Equatable, Sendable {
        case idle
        case drafting
        case translating(id: Int)
        case choosing
        case failed(String)
    }

    public enum Effect: Equatable, Sendable {
        case updateMarkedText
        case commit(String)
        case commitAfterKey(String)
        case replaceSelection(String, Selection)
        case typeOut(String)
        case startConversion(input: String, id: Int)
        case startCommand(Command, input: String, id: Int)
        case startRefine(Refinement, id: Int)
        case search(query: String, id: Int)
        case open(path: String)
        case openLink(URL)
        case runInTerminal(prompt: String)
        case continueInClaudeCode(prompt: String)
        case continueInAgent(AgentKind, prompt: String)
        case continueInCodex(prompt: String)
        case continueClaudeSession(followUp: String)
        case launchInTerminal(argv: [String])
        case startBackgroundAgent(prompt: String)
        case listAgents(id: Int)
        case openSettings
        case openSettingsAt(SettingsPlace)
        case saveNote(text: String)
        case previewReminder(input: String, id: Int)
        case addReminder(ReminderDraft, input: String)
        case startRun(Command, input: String, id: Int)
        case startScript(Command, arguments: [String], query: String, id: Int, action: Bool)
        case startBackgroundScript(Command, arguments: [String], query: String)
        case detachScript(id: Int)
        case refreshList
        case sendMessage(Recipient, text: String, command: Command)
        case commandUsed(String)
        case candidateRemoved(String)
        case rememberQuestion(QuestionHistory.Entry)
        case reask(Command, input: String, id: Int)
        case startPlan(outer: Command?, plan: CommandPlan, id: Int)
        case copy(String)
        case copyWeekStatsImage
        case readClipboard(id: Int)
        case recognizeText(image: Data, id: Int)
        case readFrontContext(id: Int)
        case frontPause(id: Int)
        case cancelConversion
        case showPanel
        case hidePanel
        case notice(String)
        case report(ReportStep)
        case inputLanguageChanged(Language)
        case armVoice(delay: Double)
        case startVoice(id: Int, language: Language)
        case stopVoice(id: Int)
        case cancelVoice(id: Int)
        case startTranslateMode(input: String, session: TranslateMode.Session, id: Int)
        case moveCaret(back: Int)
    }

    public struct Response: Equatable, Sendable {
        public var effects: [Effect]
        public var handled: Bool

        public init(effects: [Effect], handled: Bool) {
            self.effects = effects
            self.handled = handled
        }

        public static let passThrough = Response(effects: [], handled: false)
        public static func consumed(_ effects: [Effect] = []) -> Response { Response(effects: effects, handled: true) }
    }

    public struct Choice: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case original
            case version
            case rewrite(String)
            case translation(String)
            case answer
            case file(path: String)
            case reminder(ReminderDraft)
            case send
            case shown
            case item(ScriptItem)
            case issue(URL)

            public var isRewrite: Bool {
                if case .rewrite = self { return true }
                return false
            }
        }
        public var label: String
        public var kind: Kind
        public var text: String
        public var isComplete: Bool
        public var detail: String? = nil
    }

    public internal(set) var phase: Phase = .idle
    public var messages = Messages.chinese

    public struct Messages: Equatable, Sendable {
        public var notReady: String
        public var holdToTalk: String
        public var didNotHear: String
        public var chineseMode: String
        public var englishMode: String
        public var noResult: String
        public var typeAfterCommand: String
        public var nothingFound: String
        public var copied: String
        public var openedTerminal: String
        public var secureInputTerminal: String
        public var ranInTerminal: String
        public var startedInBackground: String
        public var secureInputCommand: String
        public var pasteTooLong: String
        public var nothingToPaste: String
        public var reminderWithoutTitle: String
        public var noteTooLong: String
        public var linkTooLong: String
        public var noOutput: String
        public var noteNotSaved: String
        public var pickRecipient = "先选收件人：↑↓ 选择，⏎ / Tab 确定（也可以直接输入手机号或邮箱）"
        public var codeNotRun = "粘贴来的文字里的 @py、@js 等没有运行，当作文字"
        public var frenchMode = "法"
        public var koreanMode = "韩"
        public var hindiMode = "印"
        public var codeMode = "代码"
        public var scriptNeeds = "还要写："
        public var scriptChoices = "只能是这几个之一："
        public var confirmScript = "运行「{title}」？{key} 确认"
        public var scriptRan = "已运行："
        public var scriptStarted = "在后台运行，完成后通知你："
        public var cantOpen = "打不开："
        public var openedAgent = "已在终端打开 {agent}"
        public var agentNames: [AgentKind: String] = [:]
        public var actionKeyName = "⏎"
        public var secureInputNote = "系统安全输入已开启，没有存到 Notion"
        public var secureInputPaused = "安全输入中：输入法暂停，按键直接输入"
        public var reply = ReplyMessages.chinese
        public var snippetTooLong = "要插入的文字太长：最多 \(Composer.maxNoteLength) 字"
        public var snippetSelectionTooLong = "选中的文字太长：最多 \(Composer.maxSelectionLength) 字"
        public var language = "zh-Hans"

        public var locale: Locale { Locale(identifier: language) }

        public func confirm(_ script: ScriptCommand) -> String {
            confirmScript.replacingOccurrences(of: "{title}", with: script.title).replacingOccurrences(of: "{key}", with: actionKeyName)
        }

        public func mode(_ language: Language) -> String {
            switch language {
            case .chinese: return chineseMode
            case .english: return englishMode
            case .french: return frenchMode
            case .korean: return koreanMode
            case .hindi: return hindiMode
            }
        }

        public static func make(language: String, terms: PlatformTerms = Platform.current.terms) -> Messages {
            let t = InterfaceWords(language: language)
            let app = terms.terminal == .terminalApp
            return Messages(
                notReady: t.tr("词库准备中，稍候可用", "Loading the dictionaries, one moment"),
                holdToTalk: Self.holdToTalk(t, terms),
                didNotHear: t.tr("没听清，再说一次", "Didn't catch that, try again"),
                chineseMode: t.tr("中", "Chinese"),
                englishMode: t.tr("英", "English"),
                noResult: t.tr("没有得到结果", "No result"),
                typeAfterCommand: t.tr("在命令后面写上内容", "Type something after the command"),
                nothingFound: t.tr("没有找到", "Nothing found"),
                copied: t.tr("已复制", "Copied"),
                openedTerminal: app ? t.tr("已在终端打开 Claude Code", "Opened Claude Code in Terminal")
                    : t.tr("已在终端打开 Claude Code", "Opened Claude Code in a terminal"),
                secureInputTerminal: t.tr("系统安全输入已开启（密码框或锁屏），没有打开 Claude Code", "Secure input is on (a password field or the lock screen): Claude Code was not opened"),
                ranInTerminal: app ? t.tr("已在终端运行", "Running in Terminal") : t.tr("已在终端运行", "Running in a terminal"),
                startedInBackground: t.tr("已在后台开始，做完会通知你；@tasks 查看", "Started in the background; you'll be notified when it's done (@tasks)"),
                secureInputCommand: t.tr("系统安全输入已开启（密码框或锁屏），没有运行命令", "Secure input is on (a password field or the lock screen): the command was not run"),
                pasteTooLong: t.tr("剪贴板里的文字太长：最多 \(Composer.maxPasteLength) 字", "The clipboard text is too long: \(Composer.maxPasteLength) characters at most"),
                nothingToPaste: t.tr("剪贴板里没有能用的文字", "No text on the clipboard to use"),
                reminderWithoutTitle: t.tr("写上要提醒的事，比如「明天下午3点给张三打电话」", "Write what to be reminded of, e.g. “call Bob tomorrow at 3pm”"),
                noteTooLong: t.tr("剪贴板里的文字太长：最多 \(Composer.maxNoteLength) 字", "The clipboard text is too long: \(Composer.maxNoteLength) characters at most"),
                linkTooLong: t.tr("文字太长，放不进链接：最多 \(LinkTemplate.maxInputLength) 字", "Too long for a link: \(LinkTemplate.maxInputLength) characters at most"),
                noOutput: t.tr("代码没有输出：最后写一个表达式，或者把结果打印出来", "The code printed nothing: end it with an expression, or print the result"),
                noteNotSaved: t.tr("笔记还没存，原文已复制到剪贴板", "The note wasn't saved; its text is on the clipboard"),
                pickRecipient: t.tr("先选收件人：↑↓ 选择，\(terms.enter) / Tab 确定（也可以直接输入手机号或邮箱）",
                                    "Pick a recipient first: ↑↓ choose, \(terms.enter) / Tab confirm (or type a phone number or email)"),
                codeNotRun: Features.voiceInput
                    ? t.tr("粘贴或语音来的文字里的 @py、@js 等没有运行，当作文字", "@py, @js and the like in pasted or dictated text weren't run: kept as text")
                    : t.tr("粘贴来的文字里的 @py、@js 等没有运行，当作文字", "@py, @js and the like in pasted text weren't run: kept as text"),
                frenchMode: t.tr("法", "French"),
                koreanMode: t.tr("韩", "Korean"),
                hindiMode: t.tr("印", "Hindi"),
                codeMode: t.tr("代码", "Code"),
                scriptNeeds: t.tr("还要写：", "Needs: "),
                scriptChoices: t.tr("只能是这几个之一：", "Pick one of: "),
                confirmScript: t.tr("运行「{title}」？{key} 确认", "Run {title}? {key} again"),
                scriptRan: t.tr("已运行：", "Ran "),
                scriptStarted: t.tr("在后台运行，完成后通知你：", "Running in the background, you'll be notified: "),
                cantOpen: t.tr("打不开：", "Can't open: "),
                openedAgent: app ? t.tr("已在终端打开 {agent}", "Opened {agent} in Terminal")
                    : t.tr("已在终端打开 {agent}", "Opened {agent} in a terminal"),
                secureInputNote: t.tr("系统安全输入已开启，没有存到 Notion", "Secure input is on: not saved to Notion"),
                secureInputPaused: t.tr("安全输入中：输入法暂停，按键直接输入", "Secure input: the input method is paused, keys go straight in"),
                reply: .make(language: language, terms: terms),
                snippetTooLong: t.tr("要插入的文字太长：最多 \(Composer.maxNoteLength) 字", "The text to insert is too long: \(Composer.maxNoteLength) characters at most"),
                snippetSelectionTooLong: t.tr("选中的文字太长：最多 \(Composer.maxSelectionLength) 字", "The selected text is too long: \(Composer.maxSelectionLength) characters at most"),
                language: language)
        }

        public static var chinese: Messages { make(language: "zh-Hans") }
        public static var english: Messages { make(language: "en") }
    }
    public internal(set) var activeCommand: Command?
    public internal(set) var translateMode: TranslateMode.Session?
    var modeRequestID: Int?
    public var translateModeMessages = TranslateMode.Messages.chinese

    public internal(set) var refineText: String {
        get { refineEditor.text }
        set { refineEditor = LineEditor(newValue) }
    }
    var refineEditor = LineEditor()
    var chatTextSelection: ChatTextSelection?
    public internal(set) var refinements: [Refinement.Turn] = []
    var refineRequest: Refinement.Request?
    public internal(set) var questionConversation: QuestionConversation?
    private var refineID: Int?
    public internal(set) var refineError: String?

    public var questionSession = false
    public var questionSessionAgent = SessionAgent.claude
    public var handoffChoices = ChatHandoff.defaultChoices(picked: .claude, installed: { _ in false })
    public var pickedAgent: AgentKind?
    public var providerContinue: ChatHandoff.Destination?
    public var providerAnswered: String?
    public var chatMessages = ChatMessages.chinese
    public var userGuidePath: String?
    var handoffRequested = false
    var chatMemo: ChatMemo?

    public var isRefining: Bool {
        if case let .translating(id) = phase, id == refineID { return true }
        return false
    }

    public var refineIsComposing: Bool { typesRefine && engineState.isComposing }

    public var refineLine: String? {
        guard typesRefine, !refineText.isEmpty || engineState.isComposing else { return nil }
        return refineLineShown.text
    }

    public var refineHistory: [String] { refinements.map(\.instruction) }
    public var commands: [Command] = Command.builtins {
        didSet {
            commandsByName = Self.byName(commands)
            commandsGeneration &+= 1
        }
    }
    public var commandTrigger = "@", commandTriggerOn = true
    public var magicChord: KeyShortcut?
    var draftOpenedByChord = false
    var triggerCharacter: Character { commandTrigger.first ?? "@" }
    var hiddenTrigger: String {
        guard commandTriggerOn, let scalar = commandTrigger.unicodeScalars.first?.value else { return commandTrigger }
        return UnicodeScalar(scalar + 0xFEE0).map(String.init) ?? commandTrigger
    }
    private var commandsByName = Composer.byName(Command.builtins)
    var commandsGeneration = 0
    private var paletteCache: (generation: Int, usage: CommandUsage, app: String?,
                               matches: [String: (positions: [Int], commands: [Command])]) = (-1, CommandUsage(), nil, [:])

    private static func byName(_ commands: [Command]) -> [String: Command] {
        Dictionary(commands.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func parse(_ text: String) -> (command: Command, content: String)? {
        commandAtStart(of: text).map { ($0.command, String(text[$0.content...])) }
    }

    func commandAtStart(of text: String) -> (command: Command, content: String.Index)? {
        guard commandTriggerOn || draftOpenedByChord, text.hasPrefix(commandTrigger), let space = text.firstIndex(of: " ") else { return nil }
        guard let command = commandsByName[text[text.index(after: text.startIndex)..<space].lowercased()] else { return nil }
        return (command, text.index(after: space))
    }
    public var commandUsage = CommandUsage()
    public var questionHistory = QuestionHistory()
    public var remembersQuestions = true
    public var now: () -> Date = Date.init
    public var timeZone: TimeZone = .autoupdatingCurrent
    var questionPick: (index: Int, draft: String)?
    var recalled: (entry: QuestionHistory.Entry, draftBefore: String)?
    public var claudeInBackground = false
    public var typesResults = false
    var rowsState = CandidateRowsState()
    public var pinyinScheme: PinyinScheme = .full
    var typesZhuyin: Bool { pinyinScheme == .zhuyin && engine?.language == .chinese && !engineState.isAsciiMode }
    public internal(set) var pendingReminder: ReminderDraft?
    public internal(set) var pendingIssue: IssueReport?
    public var report = ReportHooks()
    public var issueDiagnostics: () -> IssueReport.Diagnostics = {
        IssueReport.Diagnostics(appVersion: AppVersion.string, macOS: "-", architecture: "-", interfaceLanguage: "-", inputLanguages: [],
                                languagePacks: [], provider: "-", model: nil, actionKey: "-", customCommands: 0, plugins: 0, extensions: 0)
    }
    public internal(set) var searchResults: [SearchResult] = []
    var live = LiveRows<SearchResult>(limit: Composer.recentLiveLimit, shown: Composer.liveRowLimit, id: \.path)
    var completedFolder: (query: String, folder: SearchResult)?
    public var liveResults: [SearchResult] { live.rows }
    public var liveHighlight: Int { live.highlight }
    public var liveFirstShown: Int { live.firstShown }
    static let recentLiveLimit = 32
    public static let liveRowLimit = 8
    public var instantResults: (String) -> [SearchResult] = { _ in [] }
    var oneAtHighlight = 0
    var oneAtTop = 0
    var oneAtHighlightMoved = false
    var oneAtHighlightedID: String?
    var oneAtCache: (key: OneAtKey, rows: [OneAt.Action])?
    var oneAtWords: (generation: Int, words: [String: [String]]) = (-1, [:])
    var oneAtFiles = LiveRows<SearchResult>(limit: Composer.recentLiveLimit, id: \.path)
    public var appInUse: () -> String? = { nil }
    public var aiAllowed: () -> Bool = { true }
    public var parseReminder: (String) -> ReminderDraft? = { _ in nil }
    public internal(set) var selectionPending = false
    public var selectionFollows: () -> Bool = { false }
    public var selectionRangeTold: () -> Bool? = { false }
    var parkedForSelection: ParkedForSelection?
    var parkedOnRow: OneAt.Action?, selectionTold: Bool? = false, selectionEnded = false
    public private(set) var messageRecipient: Recipient?
    var recipients = LiveRows<Recipient>(limit: Composer.recentLiveLimit, id: \.handle)
    public var recipientResults: [Recipient] { recipients.rows }
    public private(set) var recipientNote: String?
    public var recipientHighlight: Int { recipients.highlight }
    public var recipientFirstShown: Int { recipients.firstShown }
    public var instantRecipients: (String) -> (rows: [Recipient], note: String?)? = { _ in nil }
    private var restoreChineseAfterOpen = false
    private var nestedLatinFrom: Int?
    var paletteHighlight = 0 {
        didSet { if paletteHighlight == 0 { paletteTop = 0 } }
    }
    private var paletteTop = 0
    public static let paletteRows = 5
    private var pendingPaste: Int?
    private var pasteCounter = 0
    private var snippetClipboard: (id: Int, draft: String)?
    public var pastesIntoDraft = true
    public var secureInputActive: () -> Bool = { false }
    public var redaction: () -> RedactionSettings? = { RedactionSettings() }
    public var launchesChecked: ((_ command: CustomCommand, _ input: String) -> Void)?
    public var noteLeavesDevice = false
    public var aiRefusal: () -> String? = { nil }
    public struct Selection: Equatable, Sendable {
        public var text: String
        public var range: Range<Int>?

        public init(text: String, range: Range<Int>? = nil) {
            self.text = text
            self.range = range
        }
    }

    public internal(set) var selection: Selection?
    public var readSelection: () -> Selection? = { nil }
    public var characterBeforeCaret: () -> Character? = { nil }
    public var finishesSuggestionPrefix: (String) -> Bool = { _ in false }
    public var typedIntoField: (String) -> Void = { _ in }
    public var holdsCodeWord: () -> Bool = { false }
    public var appTakesKeysAfterInsert = true
    public static let maxSelectionLength = 5000
    public var outputLanguages: [OutputLanguage] = [.english, .chinese]
    public var chineseCharacters: ChineseCharacters = .simplified
    public var shapeCode: ShapeCode?
    var selectionFits = false

    public internal(set) var draft = "" {
        didSet {
            if draft != oldValue {
                live.resetHighlight()
                confirmedScript = nil
            }
            if draft.isEmpty {
                draftHasOutsideText = false
                questionPick = nil
                replyState.draftEnded()
                live.clear()
                completedFolder = nil
                lists.clear(everything: true)
                (listAnswered, listActsWhenAnswered, listRerun) = (nil, nil, nil)
                oneAtFiles.clear()
            }
        }
    }
    private var confirmedScript: String?
    var replyState = ReplyState()
    public private(set) var scriptOutput: ScriptOutput?
    var lists = LiveRows<ScriptItem>(limit: Composer.recentListLimit, id: { $0.title + "\u{0}" + ($0.arg ?? "") })
    public var listHighlight: Int { lists.highlight }
    public var listFirstShown: Int { lists.firstShown }
    private var listRerun: Double?
    private var listAnswered: String?
    private var listActsWhenAnswered: String?
    static let recentListLimit = 16
    var draftHasOutsideText = false
    public internal(set) var engineState = EngineSnapshot.empty { didSet { rememberWholePinyin(); followCandidateRows() } }
    var wholePinyinSeen: (raw: String, preedit: String)?
    public internal(set) var result = ConversionResult.empty
    public internal(set) var voice = Voice.off { didSet { if voice == .off { voiceKeys.handsFree = false } } }
    public var inputLanguages: [Language] = [.chinese, .english]
    public var hasCode = false {
        didSet { if !hasCode { coding = false } }
    }
    public private(set) var coding = false
    public var voiceEnabled: Bool
    public var actionKey: ActionKey
    public internal(set) var actsAfterVoice = false
    public var engine: PinyinEngine? {
        get { hindiActive && primaryEngine != nil ? hindiEngine ?? levelOne : levelOne }
        set {
            primaryEngine = newValue
            levelOne = shown(newValue)
            engineChanged()
        }
    }
    public private(set) var primaryEngine: PinyinEngine?
    private var levelOne: PinyinEngine?
    public var removedCandidates: [String] {
        get { (levelOne as? TextReplacementsEngine)?.base.removedCandidates ?? removedKept }
        set {
            removedKept = newValue
            (levelOne as? TextReplacementsEngine)?.base.removedCandidates = newValue
        }
    }
    var removedKept: [String] = []
    public var textReplacements: () -> [String: String] = { [:] }
    private var hindiEngine: HindiEngine?
    public var hindiTables: HindiTables? {
        didSet {
            guard hindiTables != oldValue else { return }
            let typed = hindiActive ? hindiEngine?.commitComposition() ?? "" : ""
            hindiEngine = hindiTables.map(HindiEngine.init(tables:))
            if !typed.isEmpty, !draft.isEmpty { insertIntoDraft(typed) }
            if hindiEngine == nil, hindiActive { enter(fallbackLanguage(for: .hindi)) }
            engineState = engine?.snapshot() ?? .empty
            if !isLevelTwo { setLevelOnePhase() }
        }
    }
    private var hindiActive = false

    var highlightOverride: Int? {
        didSet { if highlightOverride == nil { choicesTop = 0 } }
    }
    var choicesTop = 0
    var requestCounter = 0
    private var voiceCounter = 0
    var voiceKeys = VoiceKeys()
    var shiftPressedAt: TimeInterval?
    public var shiftTapSwitches = true
    public var pointerUsedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    public var pointerMovedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    public var keyPressedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    public var fnKeyAction: () -> FnKeyAction? = { nil }
    public var modifierRoles = ModifierRoles.mac
    var optionTap = OptionTap()
    private var warnedNotReady = false
    private var draftEndsWithVoice = false

    public private(set) var pendingAccent: String?
    public private(set) var hangul = HangulComposer(tables: .none)
    public var hangulTables: HangulTables? {
        didSet {
            guard hangulTables != oldValue else { return }
            let typed = hangul.flush()
            if !typed.isEmpty, !draft.isEmpty { insertIntoDraft(typed) }
            hangul = HangulComposer(tables: hangulTables ?? .none)
            if hangulTables == nil, inputLanguage == .korean { enter(fallbackLanguage(for: .korean)) }
            if !isLevelTwo { setLevelOnePhase() }
        }
    }
    public private(set) var asciiLanguage: Language = .english

    public var inputLanguage: Language { engineState.isAsciiMode ? asciiLanguage : nativeLanguage }

    public var input: Input { coding ? .code : .language(inputLanguage) }

    public var inputs: [Input] {
        inputLanguages.map(Input.language) + (hasCode && translateMode == nil ? [.code] : [])
    }

    private func fallbackLanguage(for language: Language) -> Language {
        inputLanguages.first { $0 != language } ?? .english
    }

    private var nativeLanguage: Language { hindiActive ? .hindi : .chinese }

    public init(engine: PinyinEngine? = nil, voiceEnabled: Bool = Features.voiceInput, actionKey: ActionKey = .enter) {
        primaryEngine = engine
        self.voiceEnabled = voiceEnabled
        self.actionKey = actionKey
        levelOne = shown(engine)
        engineState = levelOne?.snapshot() ?? .empty
    }

    public var isComposing: Bool { phase != .idle }

    public var isLevelTwo: Bool {
        switch phase {
        case .translating, .choosing, .failed: return true
        case .idle, .drafting: return false
        }
    }

    public var spaceActs: Bool {
        actionKey == .space && (!engineState.isAsciiMode || draft.hasSuffix(" ") || draftEndsWithVoice)
    }

    public var markedText: String {
        if isLevelTwo { return shownDraft }
        let shown = shownDraft, after = Self.shownLength(tail)
        return String(shown.dropLast(after)) + (engineState.isComposing ? pinyinLine.text : "") + (pendingAccent ?? "") + hangul.preedit
            + appendix(voice.text) + String(shown.suffix(after))
    }

    public var markedCursor: Int {
        let before = shownDraft.count - Self.shownLength(tail) + (pendingAccent?.count ?? 0) + hangul.preedit.count
        if voice != .off { return before + appendix(voice.text).count }
        guard !isLevelTwo, engineState.isComposing else { return before }
        return before + pinyinLine.caret
    }

    var cursorTail = "", wordCut: String?

    private var tail: String {
        guard !cursorTail.isEmpty, !isLevelTwo, draft.hasSuffix(cursorTail),
              draft.count - cursorTail.count >= textStart else { return "" }
        return cursorTail
    }

    private var textStart: Int {
        guard let command = draftCommand else { return draftStartsWithTrigger ? commandTrigger.count : 0 }
        let header = "\(commandTrigger)\(command.name) "
        return draft.hasPrefix(header) ? header.count : 0
    }

    var beforeCursor: Substring { draft.dropLast(tail.count) }

    var cursorTailCount: Int { tail.count }

    var draftHasCommand: Bool { commandAtStart(of: draft) != nil }

    func insertIntoDraft(_ text: String) {
        let after = tail
        draft = String(draft.dropLast(after.count)) + text + after
        (cursorTail, wordCut) = (after, nil)
    }

    func deleteBeforeCursor() {
        let after = tail, deleted = beforeCursor.last
        guard draft.count - after.count > (after.isEmpty ? 0 : textStart) else { return }
        (draft, cursorTail) = (String(draft.dropLast(after.count).dropLast()) + after, after)
        noteDeleted(deleted)
    }

    private func moveCursor(_ event: KeyEvent) -> [Effect] {
        let after = tail, start = textStart
        let position = draft.count - after.count
        let chars = Array(draft)
        let toEdge = modifierRoles.lineEdge.map { event.modifiers.contains(Modifiers.kind($0)) } == true
            || event.key == .home || event.key == .end
        let wordwise = event.modifiers.contains(Modifiers.kind(modifierRoles.word))
        let left = event.key == .arrow(.left) || event.key == .home
        var target = position
        if toEdge {
            target = left ? start : chars.count
        } else if left {
            target = max(start, position - 1)
            if wordwise {
                while target > start, chars[target - 1] == " " { target -= 1 }
                while target > start, chars[target - 1] != " " { target -= 1 }
            }
        } else {
            target = min(chars.count, position + 1)
            if wordwise {
                while target < chars.count, chars[target] == " " { target += 1 }
                while target < chars.count, chars[target] != " " { target += 1 }
            }
        }
        cursorTail = String(chars[target...])
        return [.updateMarkedText]
    }

    public var shownDraft: String {
        if let shown = modeShownDraft { return shown }
        let trigger = triggerCharacter
        if let (text, letters) = oneAt, draft.count > 1 || engineState.isComposing {
            if letters == text, !text.isEmpty, !paletteMatches.isEmpty { return String(draft.dropFirst(commandTrigger.count)) }
            return (draftOpenedByChord ? "" : hiddenTrigger) + draft.dropFirst(commandTrigger.count).map {
                $0 == trigger ? hiddenTrigger : $0.isNewline ? Self.lineBreak : String($0)
            }.joined()
        }
        guard draft.contains(trigger) else { return draft }
        let chars = Array(draft)
        let names = commandsByName, palette = self.palette
        let paletteAt = palette.map { draft.distance(from: draft.startIndex, to: $0.at) }
        let pickingCommand = palette.map { !$0.query.isEmpty && !paletteMatches.isEmpty } ?? false
        let inCommand = draftCommand != nil
        let startsByKey = draftStartsWithTrigger, namesInText = commandTriggerOn && !takesTextAsTyped
        var out = ""
        var i = 0
        while i < chars.count {
            guard chars[i] == trigger else {
                if chars[i].isNewline { out += Self.lineBreak } else { out.append(chars[i]) }
                i += 1
                continue
            }
            var j = i + 1
            while j < chars.count, chars[j].isASCII, chars[j].isLetter || j > i + 1 && chars[j].isNumber { j += 1 }
            let name = String(chars[(i + 1)..<j]).lowercased()
            let afterWord = i > 0 && chars[i - 1].isASCII && (chars[i - 1].isLetter || chars[i - 1].isNumber)
            if !afterWord, i == 0 ? startsByKey : namesInText, names[name] != nil, j < chars.count, chars[j] == " " || "「“\"".contains(chars[j]) {
                out += String(chars[(i + 1)..<j]) + " › "
                i = chars[j] == " " ? j + 1 : j
            } else if i == paletteAt, pickingCommand {
                out += String(chars[(i + 1)..<j])
                i = j
            } else if chars.count == 1 || !inCommand && i == 0 {
                out += draftOpenedByChord ? "" : commandTrigger
                i += 1
            } else {
                out += hiddenTrigger
                i += 1
            }
        }
        if let recipient = messageRecipient, let command = draftCommand, out.hasPrefix(command.name + " › ") {
            out.insert(contentsOf: recipient.displayName + " › ", at: out.index(out.startIndex, offsetBy: command.name.count + 3))
        }
        return out
    }

    public var choices: [Choice] {
        guard isLevelTwo, !modeTranslating else { return [] }
        switch activeCommand?.kind {
        case .search?, .agents?:
            return searchResults.prefix(9).enumerated().map {
                Choice(label: String($0.offset + 1), kind: .file(path: $0.element.path), text: $0.element.name,
                       isComplete: true)
            }
        case .reminder?:
            return pendingReminder.map { [Choice(label: "1", kind: .reminder($0), text: $0.title, isComplete: true)] } ?? []
        case .run? where activeCommand?.script != nil:
            return scriptChoices
        case .generate?, .run?, .link?:
            if let chat = chatChoices { return chat }
            if activeCommand == .reply { return replyChoices }
            var out = [Choice(label: "0", kind: .original, text: originalText, isComplete: true)]
            if let line = result.versions.first {
                out.append(Choice(label: "1", kind: .answer, text: line.text, isComplete: line.isComplete))
            }
            return out
        case .message?:
            guard let line = result.versions.first, !line.text.isEmpty else { return [] }
            return [Choice(label: "⏎", kind: .send, text: line.text, isComplete: line.isComplete)]
        case .report?:
            return reportChoices
        case .convert?, .terminal?, .settings?, .note?, .snippet?, nil:
            break
        }
        return chatChoices ?? editChoices
    }

    public var highlighted: Int { highlighted(in: choices) }

    public var choicesArePaged: Bool {
        guard isLevelTwo, !modeTranslating, !isQuestionChat else { return false }
        switch activeCommand?.kind {
        case .search?, .agents?:
            return true
        case .run? where activeCommand?.script != nil:
            if case .list? = scriptOutput { return true }
            return false
        default:
            return false
        }
    }

    public var choicesFirstShown: Int {
        let all = choices
        return ListPage.first(top: choicesTop, chosen: highlighted(in: all), count: all.count)
    }

    func highlighted(in all: [Choice]) -> Int {
        if isQuestionChat { return chatHighlighted() }
        if let highlightOverride { return all.isEmpty ? 0 : min(highlightOverride, all.count - 1) }
        if activeCommand?.script != nil {
            return all.firstIndex {
                if case let .item(item) = $0.kind { return item.valid }
                return $0.kind == .answer
            } ?? 0
        }
        if activeCommand?.kind == .search || activeCommand?.kind == .agents || activeCommand?.kind == .reminder
            || activeCommand?.kind == .message || activeCommand?.kind == .report { return 0 }
        if let first = replyHighlight(all) { return first }
        if case .translating = phase { return 1 }
        if let i = all.firstIndex(where: {
            if case .translation = $0.kind { return true }
            return $0.kind == .version || $0.kind == .answer
        }) { return i }
        if let i = all.firstIndex(where: { $0.kind.isRewrite }) { return i }
        return 0
    }

    public var sentText: String {
        parse(draft).map { $0.content.trimmingCharacters(in: .whitespacesAndNewlines) } ?? draft
    }

    public var originalText: String { reopenedOriginal ?? selection?.text ?? sentWords }

    public var draftInPanel: Bool { selection != nil || selectionPending }

    public func selectionMoved() -> [Effect] {
        guard selection != nil else { return [] }
        return finish(committing: "", selection: .kept)
    }

    public static func usesSelection(_ command: Command) -> Bool {
        guard command.script == nil else { return false }
        switch command.kind {
        case .convert, .generate, .run, .link, .note, .snippet: return true
        case .terminal, .search, .agents, .settings, .reminder, .message, .report: return false
        }
    }

    public var selectionInUse: String? {
        guard let selection, selectionFits, let command = draftCommand, Self.usesSelection(command) else { return nil }
        return selection.text
    }

    public var selectionTooLong: Bool { selection != nil && !selectionFits }

    public func textLanguage(config: Config) -> Language {
        let written = config.language(of: sentText)
        return written == .english && !inputLanguage.isLatin ? inputLanguage : written
    }

    public var draftCommand: Command? { commandAtStart(of: draft)?.command }

    public var paletteQuery: String? {
        if let palette { return palette.query }
        guard let (text, letters) = oneAt else { return nil }
        return letters ?? (text.isEmpty ? "" : nil)
    }

    private var palette: (query: String, at: String.Index)? {
        guard commandTriggerOn, !isLevelTwo, voice == .off, !engineState.isComposing, tail.isEmpty, let at = triggerBeforeName,
              at != draft.startIndex else { return nil }
        let query = draft[draft.index(after: at)...]
        guard query.first?.isNumber != true else { return nil }
        let before = draft[draft.index(before: at)]
        guard draftCommand != nil, !takesTextAsTyped, WritingMode.mayStandBeforeAName(before) else { return nil }
        return (String(query), at)
    }

    private var triggerBeforeName: String.Index? {
        let trigger = triggerCharacter
        var at = draft.endIndex
        while at > draft.startIndex {
            at = draft.index(before: at)
            let c = draft[at]
            if c == trigger { return at }
            guard c.isASCII, c.isLetter || c.isNumber else { return nil }
        }
        return nil
    }

    private var takesTextAsTyped: Bool {
        guard let command = draftCommand else { return false }
        return command.kind == .note || command.kind == .reminder || command.kind == .search || command.kind == .terminal
            || command.kind == .report || command.kind == .snippet || command.runsCode
    }

    private var paletteCommands: [Command] {
        if innerCommands.generation != commandsGeneration {
            innerCommands = (commandsGeneration, commands.filter(CommandPlan.canBeInner))
        }
        guard let draftCommand, draftCommand.kind == .convert else { return innerCommands.commands }
        let written = draft[..<(palette?.at ?? draft.endIndex)]
        let pairs = commands.prefix { $0.custom == nil && $0.plugin == nil && $0.script == nil }
            .filter { $0.kind == .convert && $0 != draftCommand && WritingMode.place(of: commandTrigger + $0.name, in: written) == nil }
        return pairs + innerCommands.commands
    }
    private var innerCommands: (generation: Int, commands: [Command]) = (-1, [])

    public var paletteMatches: [Command] {
        if let palette {
            return Command.palette(palette.query, in: paletteCommands, usage: commandUsage, app: appInUse(), limit: .max)
        }
        guard let query = paletteQuery else { return [] }
        return matches(for: query)
    }

    func matches(for query: String) -> [Command] {
        let query = query.lowercased(), app = appInUse()
        if paletteCache.generation != commandsGeneration || paletteCache.usage != commandUsage || paletteCache.app != app
            || paletteCache.matches.count > 64 {
            paletteCache = (commandsGeneration, commandUsage, app, [:])
        }
        if let known = paletteCache.matches[query] { return known.commands }
        var start = query
        var candidates: [Int]?
        while !start.isEmpty, candidates == nil {
            start.removeLast()
            candidates = paletteCache.matches[start].map { $0.positions.sorted() }
        }
        let found = Command.paletteIndices(query, in: commands, candidates: candidates, usage: commandUsage, app: app)
        let matched = found.map { commands[$0] }
        paletteCache.matches[query] = (found, matched)
        return matched
    }
    public var paletteHighlighted: Int { min(paletteHighlight, max(paletteMatches.count - 1, 0)) }

    public var paletteFirstVisible: Int {
        let count = paletteMatches.count, highlight = paletteHighlighted, rows = Self.paletteRows
        var top = min(paletteTop, max(count - rows, 0))
        if highlight < top { top = highlight } else if highlight >= top + rows { top = highlight - rows + 1 }
        return max(top, 0)
    }

    public var paletteVisible: ArraySlice<Command> {
        let all = paletteMatches, first = paletteFirstVisible
        return all[first..<min(first + Self.paletteRows, all.count)]
    }

    func movePaletteHighlight(by steps: Int) {
        let count = paletteMatches.count
        guard count > 0 else { return }
        paletteHighlight = (paletteHighlighted + steps % count + count) % count
        paletteTop = paletteFirstVisible
    }

    public var recipientQuery: String? {
        guard !isLevelTwo, voice == .off, !engineState.isComposing, pickingRecipient else { return nil }
        return sentText
    }

    private var pickingRecipient: Bool { messageRecipient == nil && draftCommand?.kind == .message }

    public var currentRecipients: [Recipient] {
        guard let query = recipientQuery else { return [] }
        if recipients.query != query {
            if let found = instantRecipients(query) {
                recipients.receive(found.rows, for: query, current: query, fits: { _ in false })
                recipientNote = found.note
            } else {
                recipients.show(query, fits: { _ in true })
            }
        }
        return recipients.rows
    }

    public func receiveRecipients(_ results: [Recipient], note: String? = nil, for query: String) -> [Effect] {
        guard query == recipientQuery else { return [] }
        recipients.receive(results, for: query, current: query, fits: { _ in false })
        recipientNote = note
        return [.showPanel]
    }

    private func pickRecipient(at index: Int) -> [Effect] {
        let found = currentRecipients
        guard found.indices.contains(index), let command = draftCommand else { return [] }
        messageRecipient = found[index]
        draft = "\(commandTrigger)\(command.name) "
        clearRecipientResults()
        setLevelOnePhase()
        return [.updateMarkedText, .showPanel]
    }

    private func clearRecipientResults() {
        recipients.clear(everything: true)
        recipientNote = nil
    }

    private func handleRecipientKey(_ event: KeyEvent) -> Response? {
        guard let query = recipientQuery, event.modifiers.subtracting(.capsLock).isEmpty else { return nil }
        let found = currentRecipients
        guard !found.isEmpty else { return nil }
        switch event.key {
        case .arrow(.up), .arrow(.down):
            recipients.move(by: event.key == .arrow(.up) ? -1 : 1)
            return .consumed([.showPanel])
        case .arrow(.left), .arrow(.right):
            guard ListPage.turns(found.count) else { break }
            recipients.turnPage(by: event.key == .arrow(.left) ? -1 : 1)
            return .consumed([.showPanel])
        case .tab:
            return .consumed(pickRecipient(at: recipientHighlight))
        default:
            break
        }
        if let text = event.printableText, text.count == 1, let n = text.first?.wholeNumberValue, n >= 1, found.indices.contains(n - 1),
           !query.isEmpty, !query.contains(where: { $0.isNumber }), !RecipientSearch.looksLikePhone(query + text) {
            return .consumed(pickRecipient(at: n - 1))
        }
        return nil
    }

    public var copyableText: String? {
        if isLevelTwo, activeCommand?.script?.output == .show, let output = scriptOutput, !output.isEmpty { return output.copyText }
        if !isLevelTwo, let item = listItem { return item.copyText }
        if isLevelTwo {
            let (all, index) = isQuestionChat ? (chatPicks, chatInsertChoice ?? -1) : (choices, highlighted(in: choices))
            guard all.indices.contains(index), all[index].isComplete, !all[index].text.isEmpty else { return nil }
            if case let .file(path) = all[index].kind {
                return searchResults.first { $0.path == path }?.detail ?? path
            }
            if case let .item(item) = all[index].kind { return item.copyText }
            return all[index].text
        }
        let live = currentLiveResults
        return live.indices.contains(liveHighlight) ? live[liveHighlight].path : nil
    }

    public var wantsPanel: Bool {
        if codeWord != nil { return false }
        if let wants = modeWantsPanel { return wants }
        if isLevelTwo || voice != .off { return true }
        if oneAt != nil { return true }
        if engineState.isComposing { return !engineState.candidates.isEmpty }
        return !draft.isEmpty
    }

    public func handleKeyDown(_ event: KeyEvent) -> Response {
        var response = keyDown(returnForCommandDraft(event))
        response.effects = forField(response.effects)
        return response
    }

    private func keyDown(_ event: KeyEvent) -> Response {
        var settled: [Effect] = []
        switch whileSelectionIsRead(event) {
        case .parks?:
            parkForSelection(.key(event))
            return .consumed()
        case .settles?:
            settled = giveUpSelectionRead()
        case .edits?:
            settled = typesOnBehindParkedKey()
        case nil:
            break
        }
        var response = typedKeyDown(event)
        response.effects = settled + response.effects
        return response
    }

    private func typedKeyDown(_ event: KeyEvent) -> Response {
        if let response = handleHangulKey(event) { return response }
        let finished = finishHangul()
        let response = handleOtherKeyDown(event)
        return finished.isEmpty ? response : Response(effects: finished + response.effects, handled: response.handled)
    }

    private var typesHangul: Bool {
        inputLanguage == .korean && !isLevelTwo && voice == .off && engine != nil && palette == nil
            && draftCommand?.typesLatin != true && nestedLatinFrom == nil && !(draftStartsWithTrigger && draftCommand == nil)
    }

    private func handleHangulKey(_ event: KeyEvent) -> Response? {
        guard typesHangul else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock)
        let back = event.key == .backspace && modifiers.isEmpty && !hangul.isEmpty
        let jamo = modifiers.isSubset(of: .shift) ? hangul.tables.jamo(usage: event.usage, shift: modifiers.contains(.shift)) : nil
        guard back || jamo != nil else { return nil }
        shiftPressedAt = nil
        optionPressed = nil
        voiceKeys.keyPressed()
        var effects: [Effect] = []
        if back {
            _ = hangul.backspace()
        } else if let jamo {
            let done = hangul.feed(jamo)
            if !done.isEmpty { effects += typeFinished(done) }
        }
        setLevelOnePhase()
        return .consumed(effects + [.updateMarkedText] + (draft.isEmpty ? [] : [.showPanel]))
    }

    private func finishHangul() -> [Effect] {
        guard !hangul.isEmpty else { return [] }
        let text = hangul.flush()
        let effects = typeFinished(text)
        setLevelOnePhase()
        return effects + [.updateMarkedText]
    }

    private func typeFinished(_ text: String) -> [Effect] {
        guard !draft.isEmpty || modeCollects(text) else { return asTyped([.commit(text)]) }
        appendTyped(text)
        setLevelOnePhase()
        return []
    }

    func handleOtherKeyDown(_ event: KeyEvent) -> Response {
        shiftPressedAt = nil
        optionTapEnded(by: event)
        voiceKeys.keyPressed()
        if let response = handleCodeWordKey(event) ?? handleMagicChord(event) { return response }
        if event.isRepeat, isLevelTwo || !draft.isEmpty,
           [.enter, .keypadEnter, .space, .tab].contains(event.key)
            || isLevelTwo && event.printableText?.first?.isNumber == true {
            return .consumed()
        }
        if let response = handleChatEditingKey(event) { return response }
        if isActionKey(event), let effects = actionKeyPressed() {
            draftEndsWithVoice = false
            return .consumed(effects)
        }
        let afterVoice = draftEndsWithVoice
        draftEndsWithVoice = false
        var prefix: [Effect] = []
        switch voice {
        case let .listening(id, text) where listensHandsFree && event.key != .escape,
             let .finishing(id, text) where event.key != .escape:
            prefix = heardSoFar(id: id, text: text, because: .anotherKey)
        case let .listening(id, _), let .finishing(id, _):
            prefix = cancelVoice(id, because: event.key == .escape ? .esc : .anotherKey)
            if event.key == .escape { return .consumed(prefix) }
        case .off:
            break
        }
        let response = handleNumberedPick(event)
            ?? afterPutting(prefix) { dispatchKey(event, afterVoice: afterVoice || !prefix.isEmpty && draftEndsWithVoice) }
        return Response(effects: prefix + response.effects, handled: response.handled)
    }

    private func dispatchKey(_ event: KeyEvent, afterVoice: Bool) -> Response {
        draftEndsWithVoice = false
        var accentTyped: [Effect] = []
        if pendingAccent != nil || event.isDeadKey {
            switch handleDeadKey(event) {
            case let .done(response): return response
            case let .then(effects): accentTyped = effects
            }
        }
        let response = dispatchOtherKey(event, afterVoice: afterVoice)
        return Response(effects: accentTyped + response.effects, handled: response.handled)
    }

    private enum DeadKeyOutcome {
        case done(Response)
        case then([Effect])
    }

    private func handleDeadKey(_ event: KeyEvent) -> DeadKeyOutcome {
        if let accent = pendingAccent {
            pendingAccent = nil
            setLevelOnePhase()
            if let text = event.composed {
                guard !draft.isEmpty || modeCollects(text) || startsCodeWord(text) else { return .done(.consumed(asTyped([.commit(text)]))) }
                appendTyped(text)
                setLevelOnePhase()
                return .done(.consumed([.updateMarkedText] + (codeWord == nil ? [.showPanel] : [])))
            }
            if event.key == .backspace || event.key == .escape { return .done(.consumed([.updateMarkedText])) }
            guard !draft.isEmpty || modeCollects(accent) else { return .then(asTyped([.commit(accent)])) }
            insertIntoDraft(accent)
            return .then([.updateMarkedText])
        }
        guard event.isDeadKey, !isLevelTwo, voice == .off, let engine, !engine.snapshot().isComposing,
              !draft.isEmpty || engine.snapshot().isAsciiMode, !event.characters.isEmpty
        else { return .then([]) }
        pendingAccent = event.characters
        setLevelOnePhase()
        return .done(.consumed([.updateMarkedText]))
    }

    private func dispatchOtherKey(_ event: KeyEvent, afterVoice: Bool) -> Response {
        let modifiers = event.modifiers.subtracting(.capsLock)
        let roles = modifierRoles, primary = Modifiers.kind(roles.primary)
        let leftOrRight = event.key == .arrow(.left) || event.key == .arrow(.right)
        if modifiers == primary, event.charactersIgnoringModifiers.lowercased() == "c", let text = copyableText {
            return .consumed([.copy(text), .notice(messages.copied)])
        }
        if modifiers == primary, event.charactersIgnoringModifiers.lowercased() == "c", oneAtStatsHighlighted {
            return .consumed(copyWeekStats())
        }
        if modifiers == primary, event.charactersIgnoringModifiers.lowercased() == "v", let response = pasteIntoDraft(evenWhereTheAppPastes: pastesIntoCommand) {
            return response
        }
        if let paste = roles.pasteAnywhere, modifiers == Modifiers.kind(paste), event.charactersIgnoringModifiers.lowercased() == "v",
           let response = pasteIntoDraft(evenWhereTheAppPastes: true) {
            return response
        }
        if let edge = roles.lineEdge, modifiers == Modifiers.kind(edge), leftOrRight, !draft.isEmpty, !isLevelTwo,
           !engineState.isComposing || dropsCommandDraft, voice == .off, palette == nil, !(oneAt != nil && draft == commandTrigger) {
            return .consumed(convertBeforeCursorMove() + moveCursor(event))
        }
        if let response = handleHandoffKey(event) ?? handleReplyKey(event) ?? pinyinLineEdge(event) { return response }
        let byWord = leftOrRight && modifiers.subtracting(.shift) == Modifiers.kind(roles.word)
        if modifiers.contains(primary), !byWord {
            return dropsCommandDraft || isLatinDraft && !isLevelTwo && !draftIsNoteWithLines ? Response(effects: commitAll(), handled: false) : .passThrough
        }
        if event.key == .space, modifiers == [.shift] {
            var space = event
            space.modifiers.remove(.shift)
            return isLevelTwo ? handleLevelTwo(space) : handleLevelOne(space, afterVoice: afterVoice)
        }
        return isLevelTwo ? handleLevelTwo(event) : handleLevelOne(event, afterVoice: afterVoice)
    }

    public func handleFlagsChanged(keyCode: UInt16, modifiers: KeyModifiers, timestamp: TimeInterval) -> [Effect] {
        handleFlagsChanged(key: MacKeyCodes.key(keyCode), modifiers: modifiers, timestamp: timestamp)
    }

    public func handleFlagsChanged(key: Key, modifiers: Modifiers, timestamp: TimeInterval) -> [Effect] {
        forField(flagsChanged(key: key, modifiers: modifiers, timestamp: timestamp))
    }

    private func flagsChanged(key: Key, modifiers: KeyModifiers, timestamp: TimeInterval) -> [Effect] {
        var settled: [Effect] = []
        let tapped = optionTapHeld(key: key, modifiers: modifiers, timestamp: timestamp).map { !pointerUsedWithin($0) } == true
        if tapped, actionKey == .optionTap {
            if readsSelection, !typedTextIsEnough {
                parkForSelection(.actionKeyTap)
                return []
            }
            settled = selectionRead(nil)
            if let effects = actionKeyPressed() {
                voiceKeys.keyPressed()
                shiftPressedAt = nil
                return settled + effects
            }
        }
        if parkedForSelection != nil { return [] }
        if tapped, let typed = shapeCodeTap(key) { return settled + typed }
        return settled + modifierChanged(key: key, modifiers: modifiers, timestamp: timestamp)
    }

    private func modifierChanged(key: Key, modifiers: KeyModifiers, timestamp: TimeInterval) -> [Effect] {
        if let effects = handleVoiceKey(key: key, modifiers: modifiers, timestamp: timestamp) { return effects }
        let isShift = key.modifierKind == .shift
        let others = modifiers.subtracting([.shift, .capsLock, .function]).subtracting(.sides)
        if isShift, modifiers.contains(.shift), others.isEmpty {
            shiftPressedAt = timestamp
            return []
        }
        let held = shiftPressedAt.map { timestamp - $0 }
        let toggle = isShift && !modifiers.contains(.shift)
            && held.map { $0 <= Self.shiftTapWindow && !pointerUsedWithin(max($0, 0)) } == true
        shiftPressedAt = nil
        return toggle && shiftTapSwitches ? shiftTap() : []
    }

    public func shiftTapped() -> [Effect] {
        forField(shiftTap())
    }

    private func shiftTap() -> [Effect] {
        let switches = inputs.count > 1 || !inputs.contains(input) || restoreChineseAfterOpen || nestedLatinFrom != nil
        return voice == .off && switches ? switchInputLanguage() : []
    }

    static let shiftTapWindow: TimeInterval = 0.5
    static let optionTapWindow: TimeInterval = 0.5

    public func choose(index: Int) -> [Effect] { forField(oneAt == nil && !engineState.isComposing ? chooseEndingTheRead(index) : chooseRow(index)) }

    public func pickClicked(_ choice: Int) -> [Effect] {
        guard refineIsComposing else { return choose(index: standOnRow(of: choice)) }
        return forField(isQuestionChat ? commitChatPick(choice) : commitChoice(at: choice))
    }

    public func deleteClicked(_ choice: Int) -> [Effect] {
        refineIsComposing ? [] : deleteCandidate(index: standOnRow(of: choice))
    }

    public func deleteCandidate(index: Int) -> [Effect] {
        guard oneAt == nil else { return [] }
        return forField(deleteRow(index))
    }

    private func deleteRow(_ index: Int) -> [Effect] {
        guard voice == .off, !isLevelTwo || refineIsComposing, engineState.isComposing, let engine else { return [] }
        let shown = engine.snapshot().candidates
        guard shown.indices.contains(index), engine.deleteCandidate(onPage: index) else { return [] }
        guard let level = (engine as? TextReplacementsEngine)?.base else { return afterEngineChange(engine, effects: []) }
        removedKept = level.removedCandidates
        return afterEngineChange(engine, effects: [.candidateRemoved(shown[index].text)])
    }

    func chooseRow(_ index: Int) -> [Effect] {
        if refineIsComposing, let engine {
            guard engine.selectCandidate(onPage: index) else { return [] }
            return afterEngineChange(engine, effects: [])
        }
        if isLevelTwo { return isQuestionChat ? commitChatPick(index) : commitChoice(at: index) }
        guard voice == .off else { return [] }
        if oneAt != nil { return chooseOneAt(index) }
        if engineState.isComposing {
            guard let engine, engine.selectCandidate(onPage: index) else { return [] }
            return afterEngineChange(engine, effects: [])
        }
        if paletteQuery != nil {
            let matches = paletteMatches, row = paletteFirstVisible + index
            return matches.indices.contains(row) ? complete(matches, at: row) : []
        }
        if let items = currentList?.items {
            guard items.indices.contains(index), items[index].valid, let command = draftCommand else { return [] }
            lists.highlight(index, moved: true)
            return perform(items[index], of: command)
        }
        let live = currentLiveResults
        if !live.isEmpty {
            guard live.indices.contains(index) else { return [] }
            let path = live[index].path
            return finish(committing: "") + [opening(path)]
        }
        if recipientQuery != nil { return pickRecipient(at: index) }
        if !questionMatches.isEmpty || !questionAskRows.isEmpty { return chooseQuestionRow(index) }
        return []
    }

    public func setInputMode(_ language: Language) {
        guard engine != nil, !isComposing || typesRefine && !engineState.isComposing, hangul.isEmpty else { return }
        enter(language)
    }

    public func setInput(_ input: Input) {
        guard engine != nil, !isComposing, hangul.isEmpty, input != .code || hasCode else { return }
        enter(input)
    }

    private func enter(_ input: Input) {
        switch input {
        case let .language(language):
            enter(language)
        case .code:
            enter(.english)
            coding = hasCode
        }
    }

    private func enter(_ language: Language) {
        coding = false
        hindiActive = language == .hindi && hindiEngine != nil
        guard let engine else { return }
        let ascii = language != .chinese && language != .hindi
        if ascii { asciiLanguage = language }
        if engine.snapshot().isAsciiMode != ascii { engine.setAsciiMode(ascii) }
        engineState = engine.snapshot()
    }

    public func receive(_ newResult: ConversionResult, isFinal: Bool, id: Int) -> [Effect] {
        guard phase == .translating(id: id) else { return [] }
        if id == modeRequestID { return receiveModeTranslation(newResult, isFinal: isFinal) }
        if activeCommand?.kind == .report { return receiveReport(newResult, isFinal: isFinal) }
        keepingChatHighlight { result = newResult }
        if isFinal, activeCommand?.kind == .link {
            let text = result.versions.first?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            switch link(activeCommand!, text, counted: true) {
            case let .opened(effects): return effects
            case let .refused(message):
                phase = .failed(message)
                return [.showPanel]
            }
        }
        if isFinal {
            let answered = !result.versions.isEmpty || choices.contains { $0.kind != .original && !$0.text.isEmpty }
            if !answered, id == refineID { return refineFailed(messages.noResult) }
            if !answered, let failed = aiFirstRoundFailed(messages.noResult) { return failed }
            if id == refineID { refineID = nil }
            phase = answered ? .choosing : failing(activeCommand?.isCode == true ? messages.noOutput : messages.noResult)
            return [.showPanel] + answerIn()
        }
        return [.showPanel]
    }

    public func receiveSearch(_ results: [SearchResult], id: Int, ahead: Bool = false) -> [Effect] {
        let replacing = listsAhead(id)
        guard phase == .translating(id: id) || replacing else { return [] }
        if replacing, let picked = highlightOverride {
            let path = searchResults.indices.contains(picked) ? searchResults[picked].path : nil
            highlightOverride = results.prefix(9).firstIndex { $0.path == path }
        }
        listedAhead = ahead ? id : nil
        searchResults = results
        phase = results.isEmpty ? .failed(messages.nothingFound) : .choosing
        return [.showPanel]
    }

    private var listedAhead: Int?

    private func listsAhead(_ id: Int) -> Bool {
        listedAhead == id && phase == .choosing && activeCommand?.kind == .agents
    }

    public func fail(_ message: String, id: Int, fixedIn place: SettingsPlace? = nil) -> [Effect] {
        if listsAhead(id) {
            listedAhead = nil
            return [.notice(message)]
        }
        guard phase == .translating(id: id) else { return [] }
        if activeCommand?.kind == .report { return reportFellBack() }
        if id == modeRequestID { return modeFailed(message) }
        if id == refineID { return refineFailed(message) }
        if place == nil, let failed = aiFirstRoundFailed(message) { return failed }
        phase = failing(message)
        failureFix = place.map { (message, $0) }
        return [.showPanel]
    }

    private var failureFix: (message: String, place: SettingsPlace)?

    public var failureFixedIn: SettingsPlace? {
        guard case let .failed(message) = phase, let failureFix, failureFix.message == message else { return nil }
        return failureFix.place
    }

    private func openFailureFix(_ place: SettingsPlace) -> [Effect] {
        finish(committing: selection == nil ? sentWords : "", typed: sentWords) + [.openSettingsAt(place)]
    }

    public func receiveReminder(_ reminder: ReminderDraft, id: Int) -> [Effect] {
        guard phase == .translating(id: id) else { return [] }
        if reminder.title.isEmpty {
            phase = .failed(messages.reminderWithoutTitle)
        } else {
            pendingReminder = reminder
            phase = .choosing
        }
        return [.showPanel]
    }

    public func restoreDraft(_ command: Command, text: String) -> [Effect]? {
        guard phase == .idle, draft.isEmpty, voice == .off, !(engine?.snapshot().isComposing ?? false) else { return nil }
        (draftOpenedByChord, draft) = (!commandTriggerOn, "\(commandTrigger)\(command.name) " + text)
        draftHasOutsideText = true
        setLevelOnePhase()
        return [.updateMarkedText, .showPanel]
    }

    public func voiceText(_ text: String, id: Int) -> [Effect] { forField(heard(text, id: id)) }

    private func heard(_ text: String, id: Int) -> [Effect] {
        switch voice {
        case .listening(id, _): voice = .listening(id: id, text: text)
        case .finishing(id, _): voice = .finishing(id: id, text: text)
        default: return []
        }
        return [.updateMarkedText, .showPanel]
    }

    public func voiceFinished(_ text: String, id: Int) -> [Effect] { forField(transcript(text, id: id)) }

    private func transcript(_ text: String, id: Int) -> [Effect] {
        guard voice.id == id else { return [] }
        voice = .off
        let translate = actsAfterVoice
        actsAfterVoice = false
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else {
            setLevelOnePhase()
            return [.updateMarkedText, wantsPanel ? .showPanel : .hidePanel, .notice(messages.didNotHear)]
        }
        guard !draft.isEmpty || modeCollects(spoken) else {
            setLevelOnePhase()
            return [.commit(spoken), wantsPanel ? .showPanel : .hidePanel]
        }
        insertIntoDraft(appendix(spoken))
        draftEndsWithVoice = tail.isEmpty
        draftHasOutsideText = true
        setLevelOnePhase()
        if translate { return startAction().effects }
        return [.updateMarkedText, .showPanel]
    }

    public func voiceFailed(_ message: String, id: Int) -> [Effect] { forField(voiceFailure(message, id: id)) }

    private func voiceFailure(_ message: String, id: Int) -> [Effect] {
        guard voice.id == id else { return [] }
        voice = .off
        actsAfterVoice = false
        setLevelOnePhase()
        return [.updateMarkedText, wantsPanel ? .showPanel : .hidePanel, .notice(message)]
    }

    public func commitAll(convertingComposition: Bool = true, because reason: VoiceEnd = .focusLost) -> [Effect] {
        var effects = selectionReadOnLeaving()
        if leavesNothing { return effects + dropCommandDraft(because: reason) }
        typePendingAccent()
        var spoken = ""
        if let id = voice.id {
            spoken = voice.text
            effects += cancelVoice(id, refresh: false, because: reason, heard: .putIn)
        }
        if !isLevelTwo, convertingComposition, let engine, engine.snapshot().isComposing {
            insertIntoDraft(engine.commitComposition() ?? "")
        }
        var text = draft
        text += spoken.isEmpty ? "" : separator(before: spoken, after: text) + spoken
        return effects + finishAsTyped(text, typed: spoken.isEmpty)
    }

    public func commitAsTyped() -> [Effect] {
        typePendingAccent()
        var effects: [Effect] = []
        if let id = voice.id { effects = cancelVoice(id, refresh: false, because: .secureInput) }
        if !isLevelTwo, let engine, engine.snapshot().isComposing { insertIntoDraft(apartInDraft(engine.rawInput)) }
        return effects + finishAsTyped(draft)
    }

    public var textAsTyped: String {
        let composed = isLevelTwo ? nil : engine.flatMap { $0.snapshot().isComposing ? apartInDraft($0.rawInput) : nil }
        return beforeCursor + hangul.preedit + (pendingAccent ?? "") + (composed ?? "") + tail
    }

    private func typePendingAccent() {
        if !hangul.isEmpty { insertIntoDraft(hangul.flush()) }
        guard let accent = pendingAccent else { return }
        pendingAccent = nil
        insertIntoDraft(accent)
    }

    private func typeWaitingAccent() -> [Effect] {
        guard let accent = pendingAccent else { return [] }
        pendingAccent = nil
        if !isLevelTwo { setLevelOnePhase() }
        guard !draft.isEmpty else { return asTyped([.commit(accent)]) }
        insertIntoDraft(accent)
        return [.updateMarkedText]
    }

    private var draftIsNoteWithLines: Bool {
        draftCommand?.kind == .note && draft.contains(where: \.isNewline)
    }

    func finishAsTyped(_ text: String, typed: Bool = true) -> [Effect] {
        guard draftIsNoteWithLines, let content = parse(text)?.content else {
            let text = typedByUser(text)
            return finish(committing: text, leaving: true, selection: .kept, typed: typed ? text : nil)
        }
        let note = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return finish(committing: "", leaving: true, selection: .kept) + (note.isEmpty ? [] : [.copy(note), .notice(messages.noteNotSaved)])
    }

    public func refreshEngineState() {
        engineState = engine?.snapshot() ?? .empty
    }

    func handleLevelOne(_ event: KeyEvent, afterVoice: Bool = false) -> Response {
        guard let engine else {
            guard event.printableText != nil, !warnedNotReady else { return .passThrough }
            warnedNotReady = true
            return Response(effects: [.notice(messages.notReady)], handled: false)
        }
        let composing = engine.snapshot().isComposing
        let modifiers = event.modifiers.subtracting(.capsLock)
        if let response = handleModeKey(event) { return response }
        if composing, event.key == .forwardDelete, modifiers == .control {
            return .consumed(deleteRow(engineState.highlighted))
        }
        if composing, let response = endForSuggestionPrefix(event, engine) { return response }
        if let response = handleDigitPunctuation(event, composing: composing) ?? handleOneAtKey(event, composing: composing) { return response }
        if !composing, let response = handlePaletteKey(event) { return response }
        if event.key == .enter || event.key == .keypadEnter, modifiers.isEmpty,
           draftCommand != nil, let effects = actionKeyPressed() {
            return .consumed(effects)
        }
        if !composing {
            if !draft.isEmpty, let response = handleDraftKey(event, afterVoice: afterVoice) { return response }
            if draft.isEmpty {
                if commandTriggerOn, event.printableText == commandTrigger, magicKeyAtStart() { return openCommandList(byChord: false) }
                let shortcuts: Modifiers = [.control, .option, .command]
                if !modifiers.isDisjoint(with: shortcuts.subtracting(Modifiers.kind(modifierRoles.primary))) { return .passThrough }
                if event.modifiers.contains(.capsLock) { return .passThrough }
            }
        }

        let pending = composing || !draft.isEmpty
        var rimeEvent = event
        if composing { rimeEvent.modifiers.remove(.capsLock) }
        if event.key == .enter || event.key == .keypadEnter { rimeEvent.modifiers.remove(.shift) }
        if composing, !engineState.candidates.isEmpty, modifiers.isEmpty {
            switch candidateKey(event.key, engine, inARow: horizontalCandidates || oneAt != nil) {
            case let .send(key)?: rimeEvent = rimeEvent.replacingKey(key)
            case let .done(effects)?: return .consumed(effects)
            case nil: break
            }
        }
        guard let key = RimeKey.map(rimeEvent) else {
            if !composing, let text = event.printableText, !draft.isEmpty || modeCollects(text) {
                appendTyped(text, afterVoice: afterVoice)
                return .consumed([.updateMarkedText, .showPanel])
            }
            return pending ? .consumed() : .passThrough
        }
        let handled = engine.processKey(key.keycode, mask: key.mask)
        var effects: [Effect] = []
        if let committed = engine.takeCommit(), !committed.isEmpty {
            effects += accept(committed)
        }
        engineState = engine.snapshot()
        var consumed = handled
        if !handled, !engineState.isComposing, let text = event.printableText, !draft.isEmpty || modeCollects(text) {
            appendTyped(text, afterVoice: afterVoice)
            consumed = true
        }
        setLevelOnePhase()
        if !consumed && (engineState.isComposing || !draft.isEmpty) {
            consumed = true
        }
        let committedDirectly = effects.contains { if case .commit = $0 { return true } else { return false } }
        if !consumed && !committedDirectly { return .passThrough }
        effects += [.updateMarkedText, wantsPanel ? .showPanel : .hidePanel]
        return Response(effects: effects, handled: consumed)
    }

    private func endForSuggestionPrefix(_ event: KeyEvent, _ engine: PinyinEngine) -> Response? {
        guard draft.isEmpty, !isLevelTwo, voice == .off, engine.language == .chinese, engineState.pageNumber == 0, !typesZhuyin,
              event.modifiers.subtracting([.capsLock, .shift]).subtracting(.sides).isEmpty,
              let text = event.printableText, ["-", "_", "."].contains(text),
              finishesSuggestionPrefix(engine.rawInput + text) else { return nil }
        return .consumed(finishAsTyped(engine.rawInput + text) + [.updateMarkedText])
    }

    public static let maxPasteLength = 2000

    private func pasteIntoDraft(evenWhereTheAppPastes: Bool = false) -> Response? {
        guard pastesIntoDraft || evenWhereTheAppPastes, takesPasteAnywhere else { return nil }
        var effects: [Effect] = []
        if paletteQuery != nil, oneAt == nil { _ = complete(paletteMatches) }
        if let engine, engine.snapshot().isComposing { effects += convertComposition(engine) }
        setLevelOnePhase()
        return .consumed(effects + [.updateMarkedText, .showPanel, requestClipboard()])
    }

    public var takesPasteAnywhere: Bool {
        guard !isLevelTwo, voice == .off, !draft.isEmpty else { return false }
        if oneAt != nil { return true }
        if let query = paletteQuery, query.isEmpty || paletteMatches.isEmpty { return false }
        return true
    }

    public func pasteAnywhere(_ content: ClipboardContent?) -> [Effect]? {
        guard let response = takesFollowUpPaste ? followUpPaste() : pasteIntoDraft(evenWhereTheAppPastes: true) else { return nil }
        guard let content else { return forField(response.effects) }
        let effects = response.effects.filter { if case .readClipboard = $0 { false } else { true } }
        return forField(effects) + pasted(content, id: pasteCounter)
    }

    func requestClipboard() -> Effect {
        pasteCounter += 1
        pendingPaste = pasteCounter
        return .readClipboard(id: pasteCounter)
    }

    public func pasted(_ content: ClipboardContent, id: Int) -> [Effect] { forField(paste(content, id: id)) }

    public func pasted(_ clipboard: String?, id: Int) -> [Effect] { pasted(clipboard.map(ClipboardContent.text) ?? ClipboardContent.none, id: id) }

    private func paste(_ content: ClipboardContent, id: Int) -> [Effect] {
        guard pendingPaste == id else { return [] }
        pendingPaste = nil
        if let pending = snippetClipboard, pending.id == id {
            snippetClipboard = nil
            guard case let .text(text) = content else { return snippetPasted(nil, for: pending.draft) }
            return snippetPasted(text, for: pending.draft)
        }
        guard !isLevelTwo, voice == .off, !draft.isEmpty else { return followUpPasted(content) }
        switch content {
        case let .text(text): return pasteReplyMessage(text) ?? insertPasted(text)
        case let .image(image): return pasteScreenshot(image)
        case .none: return [.notice(messages.nothingToPaste)]
        }
    }

    func insertPasted(_ clipboard: String) -> [Effect] {
        let note = draftCommand?.kind == .note
        let limit = note ? Self.maxNoteLength : Self.maxPasteLength
        let tooLong = note ? messages.noteTooLong : messages.pasteTooLong
        if clipboard.utf16.count > limit * 8 { return [.notice(tooLong)] }
        let text = (note ? Self.noteText : Self.oneLine)(clipboard)
        guard !text.isEmpty else { return [.notice(messages.nothingToPaste)] }
        guard text.count <= limit else { return [.notice(tooLong)] }
        insertIntoDraft(text)
        draftHasOutsideText = true
        setLevelOnePhase()
        return [.updateMarkedText, .showPanel]
    }

    public static let maxNoteLength = 20_000

    static let lineBreak = " ↵ "

    static func shownLength(_ text: String) -> Int { text.reduce(0) { $0 + ($1.isNewline ? lineBreak.count : 1) } }

    static func noteText(_ text: String) -> String {
        let kept = String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            scalar.properties.generalCategory != .control || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{85}"
        }))
        return kept.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func oneLine(_ text: String) -> String {
        var out = ""
        for line in text.components(separatedBy: .newlines) {
            let part = CandidateParser.stripControls(line).trimmingCharacters(in: .whitespaces)
            guard let first = part.first else { continue }
            if let last = out.last, !(joinsLines(last) && joinsLines(first)) { out += " " }
            out += part
        }
        return out
    }

    static func isCJK(_ c: Character) -> Bool {
        joinsLines(c) || c.unicodeScalars.first.map { (0xAC00...0xD7AF).contains($0.value) } == true
    }

    static func joinsLines(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return String(c).containsHan || (0x3000...0x30FF).contains(v) || (0xFF00...0xFFEF).contains(v)
    }

    private func handlePaletteKey(_ event: KeyEvent) -> Response? {
        guard let (query, at) = palette else { return nil }
        let matches = paletteMatches
        let plain = event.modifiers.subtracting([.capsLock, .shift]).isEmpty
        switch event.key {
        case .tab where plain:
            return matches.isEmpty ? nil : .consumed(complete(matches))
        case .space where plain:
            return query.isEmpty || matches.isEmpty ? nil : .consumed(complete(matches))
        case .enter, .keypadEnter:
            if query.isEmpty || matches.isEmpty { return nil }
            return .consumed(complete(matches, run: actionKey == .enter))
        case .escape:
            draft = String(draft[..<at])
            setLevelOnePhase()
            return .consumed([.updateMarkedText, .showPanel])
        case .backspace where plain:
            noteDeleted(draft.removeLast())
            paletteHighlight = 0
            setLevelOnePhase()
            return .consumed([.updateMarkedText, .showPanel])
        case .arrow(.up), .arrow(.down):
            guard !matches.isEmpty else { return .consumed() }
            movePaletteHighlight(by: event.key == .arrow(.up) ? -1 : 1)
            return .consumed([.showPanel])
        default:
            break
        }
        if plain, let text = event.printableText, text.count == 1, let c = text.first, c.isASCII {
            let next = query + text
            if c.isLetter, !Command.palette(next, in: paletteCommands, usage: commandUsage).isEmpty {
                draft += text
                paletteHighlight = 0
                return .consumed([.updateMarkedText, .showPanel])
            }
            if c.isNumber, !query.isEmpty, case let name = query.lowercased() + text, paletteCommands.contains(where: { $0.name.hasPrefix(name) }) {
                draft += text
                paletteHighlight = 0
                return .consumed([.updateMarkedText, .showPanel])
            }
            if let n = c.wholeNumberValue, n >= 1, n <= Self.paletteRows, case let row = paletteFirstVisible + n - 1, matches.indices.contains(row) {
                return .consumed(complete(matches, at: row))
            }
        }
        return nil
    }

    func complete(_ matches: [Command], at index: Int? = nil, run: Bool = false) -> [Effect] {
        let command = matches[index ?? paletteHighlighted]
        let palette = self.palette
        let nested = palette != nil
        if command.kind == .settings, !nested {
            return finish(committing: "") + [command == .stats ? .openSettingsAt(.weekStats) : .openSettings, used(command)]
        }
        if run, command.snippet?.needsTyping == false, !nested {
            draft = "\(commandTrigger)\(command.name) "
            paletteHighlight = 0
            setLevelOnePhase()
            let effects = startAction().effects
            return phase == .idle ? effects : [.updateMarkedText, .showPanel] + effects
        }
        if run, command.script?.input == ScriptCommand.Input.none || command.kind == .report, !nested {
            draft = "\(commandTrigger)\(command.name) "
            paletteHighlight = 0
            setLevelOnePhase()
            let run = startAction().effects
            return isLevelTwo ? run : [.updateMarkedText, .showPanel] + run
        }
        draft = (palette.map { String(draft[..<$0.at]) } ?? "") + "\(commandTrigger)\(command.name) "
        paletteHighlight = 0
        if command.typesLatin || command.kind == .message && !nested, let engine, !engine.snapshot().isAsciiMode {
            typeLetters(engine)
            nestedLatinFrom = nested ? draft.count : nil
        } else if nested, command.typesLatin, inputLanguage == .korean {
            nestedLatinFrom = draft.count
        }
        setLevelOnePhase()
        return [.updateMarkedText, .showPanel]
    }

    static func abbreviatingHome(_ path: String) -> String {
        #if canImport(Darwin)
        return (path as NSString).abbreviatingWithTildeInPath
        #else
        return ExtensionStore.abbreviated(path)
        #endif
    }

    func commitPalette(then event: KeyEvent) -> Response {
        let typed = typedByUser(draft)
        let effects = finish(committing: typed, typed: typed)
        let next = handleLevelOne(event)
        guard !next.handled, !appTakesKeysAfterInsert, !typed.isEmpty else { return Response(effects: effects + next.effects, handled: next.handled) }
        let text = event.printableText
        if let text, effects.contains(where: { if case .commit = $0 { true } else { false } }) { typedIntoField(text) }
        let afterKey = effects.flatMap { effect -> [Effect] in
            guard case let .commit(typed) = effect else { return [effect] }
            return text.map { [.commit(typed + $0)] } ?? [.updateMarkedText, .commitAfterKey(typed)]
        }
        return .consumed(afterKey + next.effects)
    }

    private func appendTyped(_ text: String, afterVoice: Bool = false) {
        insertIntoDraft(afterVoice ? appendix(text) : text)
        if let from = nestedLatinFrom, text == " ", draft.count > from + 1 {
            nestedLatinFrom = nil
            restoreInputModeAfterOpen()
        }
    }

    private func handleDraftKey(_ event: KeyEvent, afterVoice: Bool) -> Response? {
        let plain = event.modifiers.subtracting(.capsLock).isEmpty
        if let response = handleRecipientKey(event) { return response }
        if let response = handleQuestionKey(event) { return response }
        if let items = currentList?.items, !items.isEmpty, plain {
            switch event.key {
            case .arrow(.up), .arrow(.down):
                moveListHighlight(by: event.key == .arrow(.up) ? -1 : 1, in: items)
                return .consumed([.showPanel])
            case .arrow(.left), .arrow(.right):
                guard ListPage.turns(items.count) else { break }
                lists.turnPage(by: event.key == .arrow(.left) ? -1 : 1, allowed: \.valid)
                return .consumed([.showPanel])
            case .tab:
                guard let complete = listItem?.autocomplete, let command = draftCommand else { return .consumed() }
                draft = "\(commandTrigger)\(command.name) " + complete
                return .consumed([.updateMarkedText, .showPanel])
            default:
                break
            }
        }
        let live = currentLiveResults
        if !live.isEmpty, plain {
            switch event.key {
            case .arrow(.up), .arrow(.down):
                self.live.move(by: event.key == .arrow(.up) ? -1 : 1)
                return .consumed([.showPanel])
            case .arrow(.left), .arrow(.right):
                guard ListPage.turns(live.count) else { break }
                self.live.turnPage(by: event.key == .arrow(.left) ? -1 : 1)
                return .consumed([.showPanel])
            case .tab:
                return .consumed(completeLivePath())
            default:
                break
            }
        }
        switch event.key {
        case .space where plain && actionKey == .space:
            if engineState.isAsciiMode, !beforeCursor.hasSuffix(" "), !afterVoice {
                insertSpaceKeepingRow()
                return .consumed([.updateMarkedText, .showPanel])
            }
            return startOnShownRow()
        case .enter, .keypadEnter:
            return .consumed(finishAsTyped(draft))
        case .backspace:
            if messageRecipient != nil, let command = draftCommand, draft == "\(commandTrigger)\(command.name) " {
                messageRecipient = nil
                if let engine, !engine.snapshot().isAsciiMode { typeLetters(engine) }
                return .consumed([.updateMarkedText, .showPanel])
            }
            if removeAttachment() { return .consumed([.updateMarkedText, .showPanel]) }
            deleteBeforeCursor()
            if draft.isEmpty, selection != nil { return .consumed(finish(committing: "", selection: .kept)) }
            setLevelOnePhase()
            return .consumed([.updateMarkedText, draft.isEmpty ? .hidePanel : .showPanel])
        case .escape:
            return .consumed(cancelDraft())
        case .arrow(.right) where plain && tail.isEmpty && showsResultRows:
            return .consumed(cancelDraft())
        case .arrow(.left), .arrow(.right), .home, .end:
            return .consumed(moveCursor(event))
        case .forwardDelete:
            let after = tail
            guard !after.isEmpty else { return .consumed() }
            (draft, cursorTail) = (String(draft.dropLast(after.count)) + after.dropFirst(), String(after.dropFirst()))
            noteDeleted(after.first)
            setLevelOnePhase()
            return .consumed([.updateMarkedText, .showPanel])
        case .tab, .arrow(.up), .arrow(.down), .pageUp, .pageDown:
            return .consumed()
        default:
            return nil
        }
    }

    private func cancelDraft() -> [Effect] {
        if selection != nil { return finish(committing: "", selection: .kept) }
        draft = ""
        setLevelOnePhase()
        return [.updateMarkedText, .hidePanel]
    }

    private var showsResultRows: Bool {
        currentList?.items.isEmpty == false || !currentLiveResults.isEmpty || recipientQuery != nil && !currentRecipients.isEmpty
            || !questionMatches.isEmpty || !questionAskRows.isEmpty
    }

    func afterEngineChange(_ engine: PinyinEngine, effects: [Effect]) -> [Effect] {
        var effects = effects
        if let committed = engine.takeCommit(), !committed.isEmpty {
            effects += accept(committed)
        }
        engineState = engine.snapshot()
        if !isLevelTwo { setLevelOnePhase() }
        effects += [.updateMarkedText, wantsPanel ? .showPanel : .hidePanel]
        return effects
    }

    private func accept(_ text: String) -> [Effect] {
        if typesRefine {
            appendRefine(apartInDraft(text))
            return []
        }
        if !draft.isEmpty || modeCollects(text) {
            insertIntoDraft(apartInDraft(text))
            return []
        }
        typedIntoField(text)
        return [.commit(text)]
    }

    func setLevelOnePhase() {
        phase = draft.isEmpty && !engineState.isComposing && hangul.isEmpty && pendingAccent == nil && voice == .off ? .idle : .drafting
        if phase == .idle {
            draftOpenedByChord = false
            (selection, selectionPending, selectionEnded) = (nil, false, false)
            parkedForSelection = nil
        }
        if messageRecipient != nil, draftCommand?.kind != .message { messageRecipient = nil }
        if recipients.query != nil, !pickingRecipient { clearRecipientResults() }
        restoreInputModeAfterOpen()
    }

    private func typeLetters(_ engine: PinyinEngine) {
        engine.setAsciiMode(true)
        asciiLanguage = .english
        restoreChineseAfterOpen = true
        engineState = engine.snapshot()
    }

    private func restoreInputModeAfterOpen() {
        if draft.isEmpty { nestedLatinFrom = nil }
        guard restoreChineseAfterOpen, draft.isEmpty || draftCommand?.typesLatin != true && nestedLatinFrom == nil && !pickingRecipient,
              let engine else { return }
        restoreChineseAfterOpen = false
        engine.setAsciiMode(false)
        engineState = engine.snapshot()
    }

    private func switchInputLanguage() -> [Effect] {
        guard engine != nil, !isLevelTwo || typesRefine else { return [] }
        let current = inputLanguage
        if nestedLatinFrom != nil, !restoreChineseAfterOpen, current == .korean {
            nestedLatinFrom = nil
            return typeWaitingAccent() + [.updateMarkedText, .notice(messages.mode(current))]
        }
        let inputs = inputs
        let next: Input
        if restoreChineseAfterOpen || nestedLatinFrom != nil || inputs.count < 2 && inputs.contains(input) {
            next = .language(current == nativeLanguage ? asciiLanguage : nativeLanguage)
        } else {
            let index = inputs.firstIndex(of: input).map { $0 + 1 } ?? 0
            next = inputs[index % inputs.count]
        }
        guard next != input else { return [] }
        var effects = endCodeWord() + typeWaitingAccent() + finishHangul()
        if current == .chinese {
            effects += toggleLatin()
        } else if let engine, engine.snapshot().isComposing, let word = engine.commitComposition() {
            effects += accept(word)
        }
        if restoreChineseAfterOpen || nestedLatinFrom != nil {
            restoreChineseAfterOpen = false
        }
        enter(next)
        return effects + [.updateMarkedText, .inputLanguageChanged(inputLanguage),
                          .notice(next == .code ? messages.codeMode : messages.mode(inputLanguage))]
    }

    private func toggleLatin() -> [Effect] {
        guard let engine, !isLevelTwo || typesRefine else { return [] }
        let before = engine.snapshot()
        let latin = before.isAsciiMode
        _ = engine.processKey(RimeKey.shiftL, mask: 0)
        _ = engine.processKey(RimeKey.shiftL, mask: RimeKey.releaseMask)
        var effects: [Effect] = []
        if let committed = engine.takeCommit(), !committed.isEmpty {
            effects += accept(apartInDraft(committed))
        }
        if engine.snapshot().isAsciiMode == latin {
            if !latin, engine.snapshot().isComposing {
                let rest = apartInDraft(engine.rawInput)
                engine.clearComposition()
                if !rest.isEmpty { effects += accept(rest) }
            }
            engine.setAsciiMode(!latin)
        }
        return afterEngineChange(engine, effects: effects)
    }

    func startVoice() -> [Effect] {
        if let row = oneAtSystemSettingsHighlighted { return doOneAt(row, run: true) }
        var effects = typeWaitingAccent() + finishHangul() + endCodeWord()
        if isLevelTwo { effects += backToDraft() }
        if paletteQuery != nil, !paletteMatches.isEmpty {
            effects += oneAt != nil ? doOneAt(.command(oneAtVoiceCommand), run: false) : complete(paletteMatches)
        }
        if let engine, engine.snapshot().isComposing, let text = engine.commitComposition(), !text.isEmpty {
            effects += accept(text)
            engineState = engine.snapshot()
        }
        voiceCounter += 1
        voice = .listening(id: voiceCounter, text: "")
        optionPressed = nil
        actsAfterVoice = false
        setLevelOnePhase()
        let language = inputLanguage
        return effects + [.updateMarkedText, .showPanel, .startVoice(id: voiceCounter, language: language)]
    }

    private func appendix(_ text: String) -> String {
        text.isEmpty ? "" : separator(before: text, after: beforeCursor) + text
    }

    private func separator(before text: String, after existing: some StringProtocol) -> String {
        guard let last = existing.last, let first = text.first else { return "" }
        let wordy: (Character) -> Bool = { $0.isLetter && !String($0).containsHan || $0.isNumber }
        return (wordy(last) || ".,!?;:".contains(last)) && wordy(first) ? " " : ""
    }

    private func handleLevelTwo(_ event: KeyEvent) -> Response {
        refineError = nil
        if let response = handleModeTranslatingKey(event) { return response }
        if let response = handleChatKey(event) ?? handleRefineKey(event) ?? handleReopenedKey(event) { return response }
        switch event.key {
        case .space:
            if activeCommand?.kind == .message || activeCommand?.kind == .report, actionKey != .space, phase == .choosing {
                return .consumed()
            }
            return .consumed(acceptInLevelTwo())
        case .enter, .keypadEnter:
            if case .failed = phase {
                if let place = failureFixedIn { return .consumed(openFailureFix(place)) }
                if activeCommand?.kind == .message { return .consumed(startAction().effects) }
                return .consumed(activeCommand?.kind == .reminder ? backToDraft()
                                 : finish(committing: selection == nil ? sentWords : "", typed: sentWords))
            }
            if event.modifiers.subtracting(.capsLock) == .shift, phase == .choosing,
               refineRequest != nil || activeCommand?.kind == .convert {
                return .consumed(finishAsTyped(draft))
            }
            return .consumed(commitChoice(at: highlighted))
        case .escape, .backspace:
            if handoffRequested, phase == .choosing {
                handoffRequested = false
                return .consumed([.showPanel])
            }
            return .consumed(refinements.isEmpty ? backToDraft() : previousResults())
        case .arrow(.up), .pageUp:
            return .consumed(moveHighlight(by: -1))
        case .arrow(.down), .pageDown:
            return .consumed(moveHighlight(by: 1))
        case .tab:
            return .consumed(moveHighlight(by: event.modifiers.contains(.shift) ? -1 : 1))
        case .arrow(.left), .arrow(.right), .home, .end, .forwardDelete:
            let arrow = event.key == .arrow(.left) || event.key == .arrow(.right)
            guard arrow, choicesArePaged, ListPage.turns(choices.count), event.modifiers.subtracting(.capsLock).isEmpty
            else { return .consumed() }
            return .consumed(turnChoicesPage(by: event.key == .arrow(.left) ? -1 : 1))
        default:
            break
        }
        guard let text = event.printableText else { return .consumed() }
        if text.count == 1, let c = text.first, c.isASCII, c.isNumber {
            if let index = choices.firstIndex(where: { $0.label == text }) { return .consumed(commitChoice(at: index)) }
            guard activeCommand?.kind == .reminder else { return .consumed() }
        }
        if isRefining || chatIsAnswering { return .consumed() }
        let back = backToDraft()
        let next = handleLevelOne(event)
        return .consumed(back + next.effects)
    }

    func runRefine(fresh: Bool = false) -> [Effect] {
        if let engine, engine.snapshot().isComposing {
            _ = convertComposition(engine)
            engineState = engine.snapshot()
        }
        let instruction = refineText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canRefine, let request = refineRequest, !instruction.isEmpty || followUpScreenshotReady else { return [.showPanel] }
        if !fresh, showsHandoff { return [.showPanel] }
        if let refusal = aiRefusal() {
            refineError = refusal
            return [.showPanel]
        }
        refinements.append(Refinement.Turn(answer: result, instruction: instruction))
        refineText = ""
        refineError = nil
        if isQuestionChat {
            recalled = nil
            var conversation = withFollowUpAttachment(questionConversation ?? QuestionConversation())
            conversation.web = followUpWeb(instruction, web: conversation.web, fresh: fresh)
            questionConversation = conversation
        }
        requestCounter += 1
        refineID = requestCounter
        phase = .translating(id: requestCounter)
        result = .empty
        highlightOverride = nil
        return [.startRefine(Refinement(request: request, turns: refinements, fresh: fresh), id: requestCounter), .showPanel]
    }

    private func previousResults() -> [Effect] {
        guard let last = popRound() else { return backToDraft() }
        var effects: [Effect] = []
        if case .translating = phase { effects.append(.cancelConversion) }
        if let engine, engine.snapshot().isComposing {
            engine.clearComposition()
            engineState = engine.snapshot()
        }
        result = last.answer
        refineID = nil
        refineError = nil
        (refineText, replyState.linePasted) = ("", false)
        highlightOverride = nil
        phase = .choosing
        return effects + [.showPanel]
    }

    private func refineFailed(_ message: String) -> [Effect] {
        guard let last = popRound(failed: true) else { return [.showPanel] }
        result = last.answer
        refineID = nil
        if refineText.isEmpty, !engineState.isComposing { (refineText, replyState.linePasted) = (last.instruction, replyState.sentLinePasted) }
        refineError = message
        highlightOverride = nil
        phase = .choosing
        return [.showPanel]
    }

    private func resetRefine() {
        if isLevelTwo, let engine, engine.snapshot().isComposing {
            engine.clearComposition()
            engineState = engine.snapshot()
        }
        (refineText, replyState.followUp, replyState.followUpImage, replyState.followUpRecognition, replyState.kept.reopened) = ("", nil, nil, nil, nil)
        (refinements, replyState.pastedSites, replyState.linePasted, replyState.sentLinePasted) = ([], [], false, false)
        refineRequest = nil
        refineID = nil
        refineError = nil
        handoffRequested = false
        chatTextSelection = nil
    }

    func startAction(saved: Bool = false) -> Response {
        if !hangul.isEmpty { insertIntoDraft(hangul.flush()) }
        guard let command = draftCommand else { return .consumed() }
        resetRefine()
        if command.kind == .snippet { return .consumed(insertSnippet(command)) }
        let typed = typedBesideFront(sentText, saved: saved)
        if let response = startReply(command, typed: typed) { return response }
        let screenshot = screenshotText(for: command)
        let selected = selectionInUse ?? (command.kind == .convert ? screenshot : nil)
        var input: String
        if let selected, !typed.isEmpty {
            input = command.kind == .generate ? Prompt.question(typed, about: selected) : typed
        } else {
            input = selected ?? typed
        }
        if let screenshot, command.kind != .convert { input = withAttached(input, screenshot) }
        if command.kind == .message { return startMessage(command, input: input) }
        if command.kind == .settings, !isLevelTwo {
            return .consumed(finish(committing: "") + [command == .stats ? .openSettingsAt(.weekStats) : .openSettings, used(command)])
        }
        if command.kind == .agents, !isLevelTwo {
            requestCounter += 1
            phase = .translating(id: requestCounter)
            result = .empty
            searchResults = []
            highlightOverride = nil
            activeCommand = command
            return .consumed([.listAgents(id: requestCounter), .updateMarkedText, .showPanel, used(command)])
        }
        if let script = command.script { return startScript(command, script, input: input) }
        if command.kind == .report { return startReport(command, sentence: input) }
        guard !input.isEmpty, command.preset == nil || selected != nil || !sentWords.isEmpty else { return .consumed([.notice(messages.typeAfterCommand)]) }
        if command.usesAI, let refusal = aiRefusal() { return .consumed([.updateMarkedText, .notice(refusal)]) }
        if command.kind == .terminal { return startInTerminal(command, input: input) }
        if command.kind == .note {
            if noteLeavesDevice, secureInputActive() { return .consumed([.updateMarkedText, .notice(messages.secureInputNote)]) }
            let usage = used(command)
            return .consumed(finish(committing: "") + [.saveNote(text: input), usage])
        }
        let local = command.kind == .search || command.kind == .reminder
        let plans = !(local || command.runsCode || selected != nil || screenshot != nil)
        let inner = plans ? innerPlan(input) : nil
        let (plan, codeLeft) = (inner?.plan, inner?.codeLeft == true)
        if let plan, plan.isEmpty { input = plan.input(outputs: []) }
        if command.kind == .link, plan?.isEmpty != false {
            guard !secureInputActive() else { return .consumed([.updateMarkedText, .notice(messages.secureInputCommand)]) }
            switch link(command, input) {
            case let .opened(effects): return .consumed(effects)
            case let .refused(message): return .consumed([.updateMarkedText, .notice(message)])
            }
        }
        let id = beginRequest(command)
        let start: Effect
        switch command {
        case _ where plan?.isEmpty == false:
            start = .startPlan(outer: command, plan: plan!, id: id)
        case _ where command.kind == .convert && selected != nil:
            start = writing(command, typed: typed, selection: selected!, id: id)
        case _ where command.kind == .generate: start = .startCommand(command, input: input, id: id)
        case _ where command.kind == .run: start = .startRun(command, input: input, id: id)
        case .open: start = .search(query: input, id: id)
        case .reminder: start = .previewReminder(input: input, id: id)
        default: start = .startConversion(input: input, id: id)
        }
        refineRequest = refinable(start, command: command, input: input)
        let untrusted = selected != nil || screenshot != nil || plan?.isEmpty == false
        let web = saved || (command.isAICommand || untrusted) && draftHasOutsideText ? SessionWeb.only([]) : SessionWeb(untrusted: untrusted, typed: typed)
        questionConversation = command == .question || command.isAICommand
            ? QuestionConversation(web: web, attachments: questionAttachments(command)) : nil
        return requestStarted(start, commands: [command] + (inner?.snippets ?? []) + (plan?.inner.map(\.command) ?? []), codeLeft: codeLeft)
    }

    func beginRequest(_ command: Command?) -> Int {
        requestCounter += 1
        phase = .translating(id: requestCounter)
        result = .empty
        searchResults = []
        (pendingReminder, pendingPaste) = (nil, nil)
        highlightOverride = nil
        activeCommand = command
        return requestCounter
    }

    private func insertSnippet(_ command: Command, clipboard: String? = nil) -> [Effect] {
        guard let template = command.snippet else { return [] }
        guard (command.custom?.text ?? "").count <= Self.maxNoteLength else { return [.notice(messages.snippetTooLong)] }
        let typed = sentText
        var fields: [String] = []
        if !template.fieldLabels.isEmpty {
            fields = ScriptCommand.split(typed, into: template.fieldLabels.count)
            let missing = zip(template.fieldLabels, fields).filter { $0.1.isEmpty }.map(\.0)
            guard missing.isEmpty else { return [.notice(messages.scriptNeeds + missing.joined(separator: ", "))] }
        } else if template.needs.contains(.input), typed.isEmpty {
            return [.notice(messages.typeAfterCommand)]
        }
        if template.needs.contains(.selection), selectionTooLong { return [.notice(messages.snippetSelectionTooLong)] }
        if template.needs.contains(.clipboard), clipboard == nil {
            let request = requestClipboard()
            snippetClipboard = (pasteCounter, draft)
            return [request]
        }
        var rendered = template.render(snippetValues(typed: typed, fields: fields, clipboard: clipboard ?? ""))
        if !template.needsTyping, !typed.isEmpty {
            rendered.text += " " + typed
            rendered.caretBack = rendered.caretBack.map { $0 + 1 + typed.utf16.count }
        }
        guard rendered.text.count <= Self.maxNoteLength else { return [.notice(messages.snippetTooLong)] }
        let text = rendered.text
        let usage = used(command)
        var effects = typesResults && !text.isEmpty ? finish(committing: "", selection: .replaced) + [.typeOut(text)]
            : finish(committing: text, selection: .replaced)
        if let back = rendered.caretBack, !text.isEmpty { effects.append(.moveCaret(back: back)) }
        return effects + [usage]
    }

    private func snippetPasted(_ clipboard: String?, for asked: String) -> [Effect] {
        guard !isLevelTwo, voice == .off, draft == asked, let command = draftCommand, command.kind == .snippet else { return [] }
        if let clipboard, clipboard.utf16.count > Self.maxNoteLength * 8 { return [.notice(messages.snippetTooLong)] }
        let text = clipboard.map(Self.noteText) ?? ""
        guard !text.isEmpty else { return [.notice(messages.nothingToPaste)] }
        return insertSnippet(command, clipboard: text)
    }

    private func snippetValues(typed: String, fields: [String], clipboard: String = "") -> SnippetValues {
        SnippetValues(input: typed, fields: fields, clipboard: clipboard, selection: selectionInUse ?? "", now: now(),
                      timeZone: timeZone, locale: messages.locale)
    }

    public var snippetPreview: String? {
        guard !isLevelTwo, let template = draftCommand?.snippet else { return nil }
        let typed = sentText
        let fields = template.fieldLabels.isEmpty ? [] : ScriptCommand.split(typed, into: template.fieldLabels.count)
        let text = template.preview(snippetValues(typed: typed, fields: fields))
        return !template.needsTyping && !typed.isEmpty ? text + " " + typed : text
    }

    private func writing(_ command: Command, typed: String, selection: String, id: Int) -> Effect {
        let other = command.preset == .translate ? PresetCommand.improve : .translate
        let (mode, rest) = WritingMode.parse(command, typed, trigger: triggerWhileOn, offered: Command.preset(other, in: commands)?.name)
        if rest.isEmpty {
            return .startConversion(input: typed.isEmpty ? selection : typed + " " + selection, id: id)
        }
        let names = outputLanguages.map(\.promptName)
        let into = names.count > 1 ? "translate into \(names[0]) (if it is already in \(names[0]): into \(names[1]))"
            : names.first.map { "translate into \($0)" } ?? "translate"
        var instruction: String
        switch mode {
        case .improve: instruction = "improve"
        case .translate: instruction = rest.isEmpty ? into : "translate"
        case .both: instruction = (rest.isEmpty ? into : "translate") + ", and improve it"
        }
        if !rest.isEmpty { instruction += ": " + rest }
        return .startCommand(.edit, input: Prompt.editRequest(instruction: instruction, text: selection), id: id)
    }

    private func startScript(_ command: Command, _ script: ScriptCommand, input: String) -> Response {
        if script.output == .list, !isLevelTwo { return .consumed(actOnList(command)) }
        let arguments: [String]
        switch script.arguments(from: input) {
        case let .success(values): arguments = values
        case let .failure(problem): return .consumed([argumentNotice(problem, script)])
        }
        if script.confirm, confirmedScript != draft {
            confirmedScript = draft
            return .consumed([.notice(messages.confirm(script))])
        }
        if script.background {
            return .consumed(finish(committing: "") + [.startBackgroundScript(command, arguments: arguments, query: input),
                                                       .notice(messages.scriptStarted + script.title), used(command)])
        }
        return .consumed(runScript(command, arguments: arguments, query: input, action: false) + [used(command)])
    }

    private func runScript(_ command: Command, arguments: [String], query: String, action: Bool) -> [Effect] {
        resetRefine()
        requestCounter += 1
        phase = .translating(id: requestCounter)
        result = .empty
        scriptOutput = nil
        searchResults = []
        pendingReminder = nil
        highlightOverride = nil
        activeCommand = command
        return [.startScript(command, arguments: arguments, query: query, id: requestCounter, action: action), .updateMarkedText, .showPanel]
    }

    public func receiveScript(_ output: ScriptOutput, isFinal: Bool, id: Int) -> [Effect] {
        guard phase == .translating(id: id), let script = activeCommand?.script else { return [] }
        guard isFinal else {
            guard script.output == .show else { return [] }
            scriptOutput = output
            return [.showPanel]
        }
        scriptOutput = output
        if script.output == .silent || output.isEmpty {
            return finish(committing: "") + [.notice(output.headline ?? messages.scriptRan + script.title)]
        }
        phase = .choosing
        return [.showPanel]
    }

    private var scriptChoices: [Choice] {
        guard let output = scriptOutput, let script = activeCommand?.script else { return [] }
        let shows = script.output == .show
        switch output {
        case let .list(list):
            return Self.itemChoices(list.items)
        case let .summary(summary, detail):
            return [Choice(label: shows ? "" : "1", kind: shows ? .shown : .answer, text: summary, isComplete: true, detail: detail)]
        case let .text(text):
            let lines = output.lines
            if shows { return lines.suffix(Self.shownLines).map { Choice(label: "", kind: .shown, text: $0, isComplete: true) } }
            let each = lines.count > 1 ? lines.prefix(8).map { $0 } : []
            return ([text] + each).enumerated().map { Choice(label: String($0.offset + 1), kind: .answer, text: $0.element, isComplete: true) }
        }
    }

    public static let shownLines = 12

    public static func itemChoicesForPanel(_ items: [ScriptItem]) -> [Choice] { itemChoices(items, numbered: false) }

    static func itemChoices(_ items: [ScriptItem], numbered: Bool = true) -> [Choice] {
        var number = 0
        return items.map { item in
            if item.valid { number += 1 }
            let label = numbered && item.valid && number <= 9 ? String(number) : ""
            return Choice(label: label, kind: .item(item), text: item.title, isComplete: true, detail: item.subtitle)
        }
    }

    public var listQuery: String? {
        guard !isLevelTwo, voice == .off, !engineState.isComposing, draftCommand?.script?.output == .list else { return nil }
        return sentText
    }

    private var listKey: String? { listQuery.flatMap { query in draftCommand.map { $0.name + "\u{0}" + query } } }

    public var currentList: ScriptList? {
        guard let key = listKey else { return nil }
        if lists.query != key {
            if let shown = lists.query, shown.prefix { $0 != "\u{0}" } != key.prefix { $0 != "\u{0}" } {
                lists.clear(everything: true)
                (listAnswered, listActsWhenAnswered, listRerun) = (nil, nil, nil)
            }
            lists.show(key, fits: { _ in true })
            if lists.knows(key) { listAnswered = key }
            firstValidListRow()
        }
        guard listAnswered != nil else { return nil }
        return ScriptList(items: lists.rows, rerun: listRerun)
    }

    public func receiveList(_ output: ScriptOutput, for query: String) -> [Effect] {
        guard query == listQuery, let key = listKey else { return [] }
        var list: ScriptList
        switch output {
        case let .list(printed): list = printed
        case let .summary(summary, detail): list = ScriptList(items: [ScriptItem(title: summary, subtitle: detail, valid: false)])
        case .text: list = ScriptList(items: output.headline.map { [ScriptItem(title: $0, valid: false)] } ?? [])
        }
        _ = currentList
        lists.receive(list.items, for: key, current: key, fits: { _ in true })
        listRerun = list.rerun
        listAnswered = key
        firstValidListRow()
        guard listActsWhenAnswered == key, let command = draftCommand else { return [.showPanel] }
        listActsWhenAnswered = nil
        guard let item = listItem else { return [.showPanel] }
        return perform(item, of: command)
    }

    private func firstValidListRow() {
        let items = lists.rows
        if lists.highlightMoved, items.indices.contains(lists.highlight), items[lists.highlight].valid { return }
        if let first = items.firstIndex(where: \.valid) { lists.highlight(first) } else { lists.resetHighlight() }
    }

    public var listItem: ScriptItem? {
        guard let key = listKey, listAnswered == key, let items = currentList?.items, items.indices.contains(listHighlight),
              items[listHighlight].valid else { return nil }
        return items[listHighlight]
    }

    private func actOnList(_ command: Command) -> [Effect] {
        if let item = listItem { return perform(item, of: command) }
        guard let key = listKey, listAnswered != key, let script = command.script else { return [] }
        if case let .failure(problem) = script.arguments(from: sentText) { return [argumentNotice(problem, script)] }
        listActsWhenAnswered = key
        return [.refreshList]
    }

    private func argumentNotice(_ problem: ScriptCommand.ArgumentProblem, _ script: ScriptCommand) -> Effect {
        switch problem {
        case let .missing(placeholders):
            if script.arguments.count == 1, script.arguments[0].placeholder.isEmpty { return .notice(messages.typeAfterCommand) }
            return .notice(messages.scriptNeeds + placeholders.joined(separator: ", "))
        case let .notAChoice(_, titles):
            return .notice(messages.scriptChoices + titles.joined(separator: ", "))
        }
    }

    private func moveListHighlight(by step: Int, in items: [ScriptItem]) {
        lists.move(by: step, allowed: \.valid)
    }

    private func perform(_ item: ScriptItem, of command: Command) -> [Effect] {
        guard item.valid else { return [] }
        let usage = used(command)
        switch item.action {
        case .insert:
            return (typesResults ? finish(committing: "", selection: .replaced) + [.typeOut(item.insertText)] : finish(committing: item.insertText)) + [usage]
        case .open:
            guard let url = item.openURL else { return [.notice(messages.cantOpen + (item.arg ?? item.title))] }
            return finish(committing: "") + [.openLink(url), usage]
        case .copy:
            return finish(committing: "") + [.copy(item.copyText), .notice(messages.copied), usage]
        case .run:
            return runScript(command, arguments: [item.arg ?? item.title], query: sentText, action: true) + [usage]
        }
    }

    private func link(_ command: Command, _ text: String, counted: Bool = false) -> LinkOutcome {
        guard text.count <= LinkTemplate.maxInputLength else { return .refused(messages.linkTooLong) }
        guard let template = command.linkTemplate, let url = LinkTemplate.url(template, input: text) else {
            return .refused(messages.noResult)
        }
        return .opened(finish(committing: "") + [.openLink(url)] + (counted ? [] : [used(command)]))
    }

    private enum LinkOutcome {
        case opened([Effect])
        case refused(String)
    }

    private func startMessage(_ command: Command, input: String) -> Response {
        guard messageRecipient != nil else {
            if !isLevelTwo, !currentRecipients.isEmpty { return .consumed(pickRecipient(at: recipientHighlight)) }
            return .consumed([.updateMarkedText, .showPanel, .notice(messages.pickRecipient)])
        }
        guard !input.isEmpty else { return .consumed([.notice(messages.typeAfterCommand)]) }
        guard !secureInputActive() else { return .consumed([.updateMarkedText, .notice(messages.secureInputCommand)]) }
        requestCounter += 1
        result = .empty
        searchResults = []
        highlightOverride = nil
        activeCommand = command
        let (plan, snippets, codeLeft) = innerPlan(input)
        let usage = (snippets + plan.inner.map(\.command)).map(used)
        let notice: [Effect] = codeLeft ? [.notice(messages.codeNotRun)] : []
        guard !plan.isEmpty else {
            phase = .choosing
            result = ConversionResult(versions: [CandidateLine(plan.input(outputs: []))])
            return .consumed([.updateMarkedText, .showPanel] + usage + notice)
        }
        phase = .translating(id: requestCounter)
        return .consumed([.startPlan(outer: command, plan: plan, id: requestCounter), .updateMarkedText, .showPanel] + usage + notice)
    }

    func innerPlan(_ input: String) -> (plan: CommandPlan, snippets: [Command], codeLeft: Bool) {
        let usable = draftHasOutsideText ? commands.filter { !$0.runsCode } : commands
        let filled = CommandPlan.make(input, commands: usable, trigger: triggerWhileOn?.first).fillingSnippets(snippetValues(typed: "", fields: []))
        let codeLeft = draftHasOutsideText && CommandPlan.make(input, commands: commands, trigger: triggerWhileOn?.first).inner.contains { $0.command.runsCode }
        return (filled.plan, filled.used, codeLeft)
    }

    public func appTookMarkedText() -> [Effect] {
        let wasRequesting = isLevelTwo
        let recording = voiceEnds(.app)
        draft = ""
        draftOpenedByChord = false
        pendingAccent = nil
        _ = hangul.flush()
        messageRecipient = nil
        engine?.clearComposition()
        engineState = engine?.snapshot() ?? .empty
        voice = .off
        actsAfterVoice = false
        pendingPaste = nil
        snippetClipboard = nil
        highlightOverride = nil
        recalled = nil
        paletteHighlight = 0
        setLevelOnePhase()
        return (wasRequesting ? [.cancelConversion] : []) + (recording.map { [.cancelVoice(id: $0)] } ?? []) + [.hidePanel]
    }

    func used(_ command: Command) -> Effect {
        commandUsage.record(command.name, in: appInUse())
        return .commandUsed(command.name)
    }

    func isActionKey(_ event: KeyEvent) -> Bool {
        let modifiers = event.modifiers.subtracting(.capsLock)
        switch actionKey {
        case .enter:
            let listening: Bool
            if case .listening = voice { listening = true } else { listening = false }
            return (event.key == .enter || event.key == .keypadEnter)
                && (modifiers.isEmpty || listening && modifiers == voiceKeyWithKeys)
        case .optionSpace:
            return event.key == .space && modifiers == Modifiers.kind(modifierRoles.actionTap)
        case let .shortcut(key):
            return key.matches(event, roles: modifierRoles)
        case .space:
            return listensHandsFree && event.key == .space && modifiers.isEmpty
        case .optionTap:
            return false
        }
    }

    func actionKeyPressed() -> [Effect]? {
        guard let engine else { return nil }
        if isLevelTwo { return isQuestionChat ? continueChat() : acceptInLevelTwo() }
        if oneAt != nil { return oneAtActionKey() }
        if paletteQuery != nil { return paletteMatches.isEmpty ? nil : complete(paletteMatches, run: true) }
        guard draftCommand != nil else { return nil }
        if voice != .off { return actAfterVoice() }
        if let index = questionHighlight { return showSavedAnswer(at: index) }
        if opensLiveResult {
            let path = currentLiveResults[liveHighlight].path
            return finish(committing: "") + [opening(path)]
        }
        return convertAndStart(engine)
    }

    private func actAfterVoice() -> [Effect] {
        actsAfterVoice = true
        if case let .listening(id, text) = voice { return releaseVoice(id: id, text: text) }
        return [.showPanel]
    }

    private static let maxPicks = 16

    func convertComposition(_ engine: PinyinEngine) -> [Effect] {
        var effects: [Effect] = []
        for _ in 0..<(typesZhuyin ? 0 : Self.maxPicks) {
            let before = engine.snapshot()
            guard before.isComposing else { break }
            _ = engine.processKey(RimeKey.space, mask: 0)
            let committed = engine.takeCommit() ?? ""
            if !committed.isEmpty { effects += accept(committed) }
            if committed.isEmpty, engine.snapshot() == before { break }
        }
        if engine.snapshot().isComposing, let rest = engine.commitComposition(), !rest.isEmpty {
            effects += accept(rest)
        }
        engineState = engine.snapshot()
        return effects
    }

    private func acceptInLevelTwo() -> [Effect] {
        if typesRefine, actionKey != .enter, !refineText.isEmpty || engineState.isComposing { return runRefine() }
        if case .failed = phase {
            if let place = failureFixedIn { return openFailureFix(place) }
            return activeCommand?.kind == .reminder ? backToDraft() : startAction().effects
        }
        return commitChoice(at: highlighted)
    }

    func backToDraft() -> [Effect] {
        var effects: [Effect] = []
        if case .translating = phase { effects.append(.cancelConversion) }
        resetRefine()
        result = .empty
        scriptOutput = nil
        searchResults = []
        pendingReminder = nil
        pendingIssue = nil
        activeCommand = nil
        highlightOverride = nil
        if let recalled { draft = recalled.draftBefore }
        recalled = nil
        setLevelOnePhase()
        return effects + [.updateMarkedText, wantsPanel ? .showPanel : .hidePanel]
    }

    public static func picks(_ choice: Choice) -> Bool {
        guard choice.isComplete else { return false }
        switch choice.kind {
        case .issue: return true
        case .shown: return false
        case let .item(item): return item.valid
        default: return !choice.text.isEmpty
        }
    }

    func commitChoice(at index: Int) -> [Effect] {
        let all = choices
        guard all.indices.contains(index), all[index].isComplete else { return [] }
        if case let .issue(url) = all[index].kind, let command = activeCommand { return openReport(url, command) }
        guard !all[index].text.isEmpty else { return [] }
        if all[index].kind == .original, selection != nil, !showsReopenedResult { return finish(committing: "", selection: .kept) }
        if case let .file(path) = all[index].kind { return finish(committing: "") + [opening(path)] }
        if all[index].kind == .shown { return finish(committing: "") }
        if case let .item(item) = all[index].kind, let command = activeCommand { return perform(item, of: command) }
        if case let .reminder(reminder) = all[index].kind {
            let input = sentText
            return finish(committing: "") + [.addReminder(reminder, input: input)]
        }
        if case .send = all[index].kind, let recipient = messageRecipient, let command = activeCommand {
            return finish(committing: "") + [.sendMessage(recipient, text: all[index].text, command: command), used(command)]
        }
        if let effects = commitReply(all[index]) { return effects }
        if typesResults { return finish(committing: "", selection: .replaced) + [.typeOut(all[index].text)] }
        return finish(committing: all[index].text)
    }

    enum SelectionEnd {
        case replaced
        case kept
    }

    func finish(committing text: String, leaving: Bool = false, selection end: SelectionEnd? = nil,
                typed: String? = nil) -> [Effect] {
        let typed = draftHasOutsideText ? nil : typed
        let (selected, inTheWay) = (selection, end == .kept && selectionInTheWay)
        (selection, selectionPending, selectionEnded) = (nil, false, false)
        parkedForSelection = nil
        var effects: [Effect] = []
        if case let .translating(id) = phase {
            effects.append(leaving && activeCommand?.script?.output == .show ? .detachScript(id: id) : .cancelConversion)
        }
        resetRefine()
        if let id = voice.id { effects += cancelVoice(id, refresh: false, because: .other) }
        engine?.clearComposition()
        engineState = engine?.snapshot() ?? .empty
        (draft, draftOpenedByChord) = ("", false)
        pendingAccent = nil
        _ = hangul.flush()
        messageRecipient = nil
        clearRecipientResults()
        draftEndsWithVoice = false
        actsAfterVoice = false
        result = .empty
        scriptOutput = nil
        listAnswered = nil
        listActsWhenAnswered = nil
        searchResults = []
        pendingReminder = nil
        pendingIssue = nil
        activeCommand = nil
        recalled = nil
        paletteHighlight = 0
        pendingPaste = nil
        snippetClipboard = nil
        live.clear()
        lists.clear(everything: true)
        oneAtFiles.clear()
        oneAtReset()
        highlightOverride = nil
        phase = .idle
        restoreInputModeAfterOpen()
        effects.append(.hidePanel)
        if let selected {
            if (end ?? (text.isEmpty ? .kept : .replaced)) == .replaced {
                effects.append(.replaceSelection(text, selected))
                if let typed { typedIntoField(typed) }
            }
        } else {
            let text = inTheWay ? "" : text
            effects.append(text.isEmpty ? .updateMarkedText : .commit(text))
            if let typed, !text.isEmpty { typedIntoField(typed) }
        }
        return effects
    }

    func asTyped(_ effects: [Effect]) -> [Effect] {
        for case let .commit(text) in effects { typedIntoField(text) }
        return effects
    }
}
