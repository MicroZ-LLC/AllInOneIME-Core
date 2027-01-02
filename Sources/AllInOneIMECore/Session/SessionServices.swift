import Foundation

public struct SessionServices {
    public var converter: Converter
    @Wired public var warmsConnections = false
    public var loadSettings: () -> Config
    @Wired public var redactionSettings: (() -> RedactionSettings?)? = nil

    @Wired public var levelOne: () -> LevelOne = { .none }
    @Wired public var engineIsValid: (PinyinEngine) -> Bool = { _ in true }
    @Wired public var keyTranslator: () -> (any KeyTranslator)? = { nil }
    @Wired public var hangulTables: () -> HangulTables? = { nil }
    @Wired public var hindiTables: () -> HindiTables? = { nil }
    @Wired public var usableLanguages: ([Language]) -> [Language] = { $0.filter { $0 != .korean && $0 != .hindi } }
    @Wired public var voiceSupported: () -> Bool = { false }
    @Wired public var englishDictionary: () -> EnglishDictionary? = { nil }
    @Wired public var textReplacements: () -> [String: String] = { [:] }
    @Wired public var learnEnglishWord: (String) -> Void = { _ in }
    @Wired public var removeCandidate: (String) -> Void = { _ in }
    @Wired public var unwrittenRemovals: (() -> [String])? = nil
    @Wired public var englishTypedOnce = EnglishWords.TypedOnce()
    @Wired public var englishWordsHeld = EnglishWords.Held()

    @Wired public var absentCommands: Set<String> = []
    @Wired public var agentsRunInBackground = true
    @Wired public var loadCommandUsage: () -> CommandUsage = { CommandUsage() }
    @Wired public var saveCommandUsage: (CommandUsage) -> Void = { _ in }
    @Wired public var loadQuestionHistory: () -> QuestionHistory = { QuestionHistory() }
    @Wired public var recordQuestion: (QuestionHistory.Entry) -> Void = { _ in }
    @Wired public var loadOpenHistory: () -> OpenHistory = { OpenHistory() }
    @Wired public var recordOpen: (String) -> Void = { _ in }
    @Wired public var loadRecentHandles: () -> [String] = { [] }
    @Wired public var saveRecentHandles: ([String]) -> Void = { _ in }
    @Wired public var weekStats = WeekStats()

    @Wired public var secureInputActive: () -> Bool = { false }
    @Wired public var pointerUsedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    @Wired public var buttonUsedWithin: ((_ seconds: TimeInterval) -> Bool)? = nil
    @Wired public var keyPressedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    @Wired public var pointerMovedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    @Wired public var isVoiceKeyHeld: () -> Bool = { false }
    @Wired public var fnKeyAction: () -> FnKeyAction? = { nil }
    @Wired public var recognizeText: any TextRecognizer = Platform.current.text
    @Wired public var pastesInTerminal: () -> Bool = { false }
    @Wired public var page: (_ app: String?) -> PageSource? = { _ in nil }
    @Wired public var frontContext: ((_ app: String?) -> (@Sendable () throws -> FrontContext?)?)? = nil
    @Wired public var frontContextAllowed: () -> Bool = { true }
    @Wired public var recentMessages: (_ app: String?) -> Autocomplete.MessagesReader? = { _ in nil }
    @Wired public var wakesTree: (_ app: String?) -> Bool = { _ in false }
    @Wired public var staleAfterBackspace: (_ app: String?) -> Bool = { _ in false }
    @Wired public var emptiedUnseen: (_ app: String?) -> Bool = { _ in false }
    public var frontPause: TimeInterval = FrontPointer.pause
    @Wired public var needsTheUser: @Sendable (Error) -> Bool = { ($0 as? NoteError)?.needsTheUser ?? false }
    @Wired public var errorKind: @Sendable (Error) -> String? = { _ in nil }

    @Wired public var searchFiles: @Sendable (_ query: String, _ history: OpenHistory) async -> [SearchResult] = { _, _ in [] }
    @Wired public var instantResults: (_ query: String, _ history: OpenHistory) -> [SearchResult] = { _, _ in [] }
    @Wired public var searchFileNames: @Sendable (_ query: String, _ history: OpenHistory) async -> [SearchResult] = { _, _ in [] }
    @Wired public var runInTerminal: (_ arguments: [String], _ prompt: String) throws -> Void = { _, _ in
        throw SessionServicesError.unsupported
    }
    @Wired public var continueInAgent: (_ arguments: [String], _ prompt: String) throws -> Void = { _, _ in
        throw SessionServicesError.unsupported
    }
    @Wired public var continueClaudeSession: (_ followUp: String) async throws -> Void = { _ in throw SessionServicesError.unsupported }
    @Wired public var agentInstalled: (AgentKind, _ custom: [String]) -> Bool = { _, _ in false }
    @Wired public var appInstalled: (_ bundleID: String) -> Bool = { _ in false }
    @Wired public var launchInTerminal: ([String]) throws -> Void = { _ in throw SessionServicesError.unsupported }
    @Wired public var programInstalled: @Sendable (String) -> Bool = { _ in false }
    @Wired public var startAgent: @Sendable (String) async throws -> String = { _ in throw SessionServicesError.unsupported }
    @Wired public var keepAgentPlace: (AgentPlace) -> (@Sendable (_ id: String) -> Void)? = { _ in nil }
    @Wired public var showInAgentReply: @Sendable (_ id: String, _ hidden: Redaction) -> Void = { _, _ in }
    @Wired public var listAgents: @Sendable () async throws -> [(session: AgentSession, reply: String?)] = { [] }
    @Wired public var lastAgents: () -> [(session: AgentSession, reply: String?)]? = { nil }
    @Wired public var agentReturns: () -> [String: AgentTaskReturn] = { [:] }
    @Wired public var markAgentSpot: () -> @Sendable (_ id: String) -> Void = { { _ in } }
    @Wired public var agentSpots: () -> Set<String> = { [] }
    @Wired public var runProgram: @Sendable (CustomCommand, String) -> AsyncThrowingStream<ConversionUpdate, Error> = { command, input in
        CommandRunner.run(command, input: input)
    }
    @Wired public var runPlugin: @Sendable (InstalledPlugin, String, Language) -> AsyncThrowingStream<ConversionUpdate, Error> = {
        _, _, _ in
        AsyncThrowingStream { $0.finish(throwing: SessionServicesError.unsupported) }
    }
    @Wired public var loadExtensions: (Config, _ rescan: Bool) -> ExtensionIndex = { _, _ in .empty }
    @Wired public var extensionPreferences: @Sendable (ExtensionBundle, Config) -> [String: String] = { _, _ in [:] }
    @Wired public var startScript:
        (
            ScriptCommand, _ arguments: [String], _ environment: [String: String],
            _ event: @escaping @Sendable (ScriptRunEvent) -> Void
        ) -> Int? = { _, _, _, _ in nil }
    @Wired public var cancelScript: (Int) -> Void = { _ in }
    @Wired public var detachScript: (Int) -> Void = { _ in }
    @Wired public var startScriptInBackground:
        (
            ScriptCommand, _ arguments: [String],
            _ prepare: @escaping @Sendable () async -> Result<[String: String], DescribedError>,
            _ say: @escaping (String) -> Void
        ) -> Void = { _, _, _, say in
            say(UIText.describe(SessionServicesError.unsupported))
        }
    @Wired public var plugins: (_ rescan: Bool) -> [InstalledPlugin] = { _ in [] }
    @Wired public var rescanPlugins: ((_ scanned: @escaping @Sendable () -> Void) -> Void)? = nil
    @Wired public var scriptStatus: (ScriptCommand) -> String? = { _ in nil }
    @Wired public var refreshStatuses:
        (
            _ shown: [ScriptCommand], _ environment: @escaping @Sendable (ScriptCommand) async -> [String: String]?,
            _ ended: @escaping @Sendable () -> Void
        ) -> Void = { _, _, _ in }
    @Wired public var jargon: (Config) -> [JargonEntry] = { _ in [] }
    @Wired public var issueDiagnostics: (Config, _ plugins: Int, _ extensions: Int) -> IssueReport.Diagnostics = {
        config, plugins, extensions in
        IssueReport.Diagnostics(
            config: config, macOS: "-", architecture: "-", interfaceLanguage: config.uiLanguage ?? UIText.language,
            languagePacks: [], plugins: plugins, extensions: extensions)
    }
    @Wired public var translateChip: () -> TranslateMode.Chip? = { nil }
    @Wired public var autocomplete: AutocompleteStore
    public var inlineAnswerPlace: () -> InlineAnswer.Place = { .current }
    @Wired public var accountMail: () -> String? = { nil }
    @Wired public var currencyRates = CurrencyRatesStore(file: nil) { throw SessionServicesError.unsupported }
    @Wired public var systemAnswersSums: (_ app: String?) -> Bool = { _ in false }
    @Wired public var keptResults = KeptResultStore()
    @Wired public var resultCounts = ResultCountStore()
    @Wired public var learned: LearnedStore
    public var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    @Wired public var appName: (String) -> String? = { _ in nil }
    @Wired public var takeRenameNotice: (Composer.ReplyMessages) -> String? = { _ in nil }

    @Wired public var noteDestination: (NoteSettings) -> any NoteDestination = { _ in NoDestination() }
    @Wired public var noteSaved: @Sendable (SavedNoteRef) -> Void = { _ in }
    public var parseReminder: (String) -> ReminderDraft = { ReminderParser().parse($0, now: Platform.current.clock.now) }
    @Wired public var addReminder: @Sendable (ReminderDraft) async throws -> Void = { _ in throw SessionServicesError.unsupported }
    @Wired public var reminderRemark: @Sendable (ReminderDraft) -> String? = { _ in nil }
    @Wired public var loadContacts: @Sendable () async -> [Contact]? = { nil }
    @Wired public var cachedContacts: () -> [Contact]? = { nil }
    @Wired public var messageSender: any MessageSender = NoMessageSender()

    @Wired public var suggestions = SuggestionsServices()

    @Wired public var clipboardHistory = ClipboardHistoryServices()

    @Wired public var reportTrace = ReportTraceRecorder()
    @Wired public var recentProblems: () -> [String] = { [] }
    @Wired public var reportScreenshot: (_ typed: Bool) -> ReportScreenshot = { _ in .none }
    @Wired public var sendReport: ReportDelivery.Send = { _ in throw SessionServicesError.unsupported }

    var takesReminders: Bool { _addReminder.isWired }

    public init(converter: Converter = Converter(), loadSettings: @escaping () -> Config = { .default }) {
        self.converter = converter
        self.loadSettings = loadSettings
        let store = AutocompleteStore()
        autocomplete = store
        learned = LearnedStore(file: nil, autocomplete: store, temperature: TemperatureSupport(file: nil))
    }

    struct NoDestination: NoteDestination {
        var name: String { "-" }
        var leavesDevice: Bool { false }
        func save(_ draft: NoteDraft) async throws -> SavedNoteRef { throw SessionServicesError.unsupported }
        func check() async throws -> String { throw SessionServicesError.unsupported }
    }

    struct NoMessageSender: MessageSender {
        func send(_ text: String, to recipient: Recipient) async throws { throw SessionServicesError.unsupported }
    }
}

public enum LevelOne {
    case engine(PinyinEngine)
    case starting
    case none
}

public struct PageSource {
    public var wake: () -> Void
    public var release: () -> Void
    public var reader: () -> @Sendable () -> PageContext?

    public init(wake: @escaping () -> Void, release: @escaping () -> Void, reader: @escaping () -> @Sendable () -> PageContext?) {
        self.wake = wake
        self.release = release
        self.reader = reader
    }
}

public enum FileSearchProgress {
    @TaskLocal public static var found: (@Sendable ([SearchResult]) -> Void)?
}

public enum SessionServicesError: Error, Equatable, Sendable {
    case unsupported
}
