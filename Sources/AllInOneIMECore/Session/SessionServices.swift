import Foundation

public struct SessionServices {
    public var converter: Converter
    public var warmsConnections = false
    public var loadSettings: () -> Config
    public var redactionSettings: (() -> RedactionSettings?)?

    public var levelOne: () -> LevelOne = { .none }
    public var engineIsValid: (PinyinEngine) -> Bool = { _ in true }
    public var keyTranslator: () -> (any KeyTranslator)? = { nil }
    public var hangulTables: () -> HangulTables? = { nil }
    public var hindiTables: () -> HindiTables? = { nil }
    public var usableLanguages: ([Language]) -> [Language] = { $0.filter { $0 != .korean && $0 != .hindi } }
    public var voiceSupported: () -> Bool = { false }
    public var englishDictionary: () -> EnglishDictionary? = { nil }
    public var textReplacements: () -> [String: String] = { [:] }
    public var learnEnglishWord: (String) -> Void = { _ in }
    public var removeCandidate: (String) -> Void = { _ in }
    public var unwrittenRemovals: (() -> [String])?
    public var englishTypedOnce = EnglishWords.TypedOnce()
    public var englishWordsHeld = EnglishWords.Held()

    public var absentCommands: Set<String> = []
    public var agentsRunInBackground = true
    public var loadCommandUsage: () -> CommandUsage = { CommandUsage() }
    public var saveCommandUsage: (CommandUsage) -> Void = { _ in }
    public var loadQuestionHistory: () -> QuestionHistory = { QuestionHistory() }
    public var recordQuestion: (QuestionHistory.Entry) -> Void = { _ in }
    public var loadOpenHistory: () -> OpenHistory = { OpenHistory() }
    public var recordOpen: (String) -> Void = { _ in }
    public var loadRecentHandles: () -> [String] = { [] }
    public var saveRecentHandles: ([String]) -> Void = { _ in }
    public var weekStats = WeekStats()

    public var secureInputActive: () -> Bool = { false }
    public var pointerUsedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    public var buttonUsedWithin: ((_ seconds: TimeInterval) -> Bool)?
    public var keyPressedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    public var pointerMovedWithin: (_ seconds: TimeInterval) -> Bool = { _ in false }
    public var isVoiceKeyHeld: () -> Bool = { false }
    public var fnKeyAction: () -> FnKeyAction? = { nil }
    public var recognizeText: any TextRecognizer = Platform.current.text
    public var pastesInTerminal: () -> Bool = { false }
    public var page: (_ app: String?) -> PageSource? = { _ in nil }
    public var frontContext: ((_ app: String?) -> (@Sendable () throws -> FrontContext?)?)?
    public var frontContextAllowed: () -> Bool = { true }
    public var recentMessages: (_ app: String?) -> Autocomplete.MessagesReader? = { _ in nil }
    public var wakesTree: (_ app: String?) -> Bool = { _ in false }
    public var staleAfterBackspace: (_ app: String?) -> Bool = { _ in false }
    public var emptiedUnseen: (_ app: String?) -> Bool = { _ in false }
    public var frontPause: TimeInterval = FrontPointer.pause
    public var needsTheUser: @Sendable (Error) -> Bool = { ($0 as? NoteError)?.needsTheUser ?? false }
    public var errorKind: @Sendable (Error) -> String? = { _ in nil }

    public var searchFiles: @Sendable (_ query: String, _ history: OpenHistory) async -> [SearchResult] = { _, _ in [] }
    public var instantResults: (_ query: String, _ history: OpenHistory) -> [SearchResult] = { _, _ in [] }
    public var searchFileNames: @Sendable (_ query: String, _ history: OpenHistory) async -> [SearchResult] = { _, _ in [] }
    public var runInTerminal: (_ arguments: [String], _ prompt: String) throws -> Void = { _, _ in throw SessionServicesError.unsupported }
    public var continueInAgent: (_ arguments: [String], _ prompt: String) throws -> Void = { _, _ in throw SessionServicesError.unsupported
    }
    public var continueClaudeSession: (_ followUp: String) async throws -> Void = { _ in throw SessionServicesError.unsupported }
    public var agentInstalled: (AgentKind, _ custom: [String]) -> Bool = { _, _ in false }
    public var appInstalled: (_ bundleID: String) -> Bool = { _ in false }
    public var launchInTerminal: ([String]) throws -> Void = { _ in throw SessionServicesError.unsupported }
    public var programInstalled: @Sendable (String) -> Bool = { _ in false }
    public var startAgent: @Sendable (String) async throws -> String = { _ in throw SessionServicesError.unsupported }
    public var keepAgentPlace: (AgentPlace) -> (@Sendable (_ id: String) -> Void)? = { _ in nil }
    public var showInAgentReply: @Sendable (_ id: String, _ hidden: Redaction) -> Void = { _, _ in }
    public var listAgents: @Sendable () async throws -> [(session: AgentSession, reply: String?)] = { [] }
    public var lastAgents: () -> [(session: AgentSession, reply: String?)]? = { nil }
    public var agentReturns: () -> [String: AgentTaskReturn] = { [:] }
    public var markAgentSpot: () -> @Sendable (_ id: String) -> Void = { { _ in } }
    public var agentSpots: () -> Set<String> = { [] }
    public var runProgram: @Sendable (CustomCommand, String) -> AsyncThrowingStream<ConversionUpdate, Error> = { command, input in
        CommandRunner.run(command, input: input)
    }
    public var runPlugin: @Sendable (InstalledPlugin, String, Language) -> AsyncThrowingStream<ConversionUpdate, Error> = { _, _, _ in
        AsyncThrowingStream { $0.finish(throwing: SessionServicesError.unsupported) }
    }
    public var loadExtensions: (Config, _ rescan: Bool) -> ExtensionIndex = { _, _ in .empty }
    public var extensionPreferences: @Sendable (ExtensionBundle, Config) -> [String: String] = { _, _ in [:] }
    public var startScript:
        (
            ScriptCommand, _ arguments: [String], _ environment: [String: String],
            _ event: @escaping @Sendable (ScriptRunEvent) -> Void
        ) -> Int? = { _, _, _, _ in nil }
    public var cancelScript: (Int) -> Void = { _ in }
    public var detachScript: (Int) -> Void = { _ in }
    public var startScriptInBackground:
        (
            ScriptCommand, _ arguments: [String],
            _ prepare: @escaping @Sendable () async -> Result<[String: String], DescribedError>,
            _ say: @escaping (String) -> Void
        ) -> Void = { _, _, _, say in
            say(UIText.describe(SessionServicesError.unsupported))
        }
    public var plugins: (_ rescan: Bool) -> [InstalledPlugin] = { _ in [] }
    public var rescanPlugins: ((_ scanned: @escaping @Sendable () -> Void) -> Void)?
    public var scriptStatus: (ScriptCommand) -> String? = { _ in nil }
    public var refreshStatuses:
        (
            _ shown: [ScriptCommand], _ environment: @escaping @Sendable (ScriptCommand) async -> [String: String]?,
            _ ended: @escaping @Sendable () -> Void
        ) -> Void = { _, _, _ in }
    public var jargon: (Config) -> [JargonEntry] = { _ in [] }
    public var issueDiagnostics: (Config, _ plugins: Int, _ extensions: Int) -> IssueReport.Diagnostics = { config, plugins, extensions in
        IssueReport.Diagnostics(
            config: config, macOS: "-", architecture: "-", interfaceLanguage: config.uiLanguage ?? UIText.language,
            languagePacks: [], plugins: plugins, extensions: extensions)
    }
    public var translateChip: () -> TranslateMode.Chip? = { nil }
    public var autocomplete = AutocompleteStore()
    public var inlineAnswerPlace: () -> InlineAnswer.Place = { .current }
    public var accountMail: () -> String? = { nil }
    public var currencyRates = CurrencyRatesStore(file: nil) { throw SessionServicesError.unsupported }
    public var systemAnswersSums: (_ app: String?) -> Bool = { _ in false }
    public var keptResults = KeptResultStore()
    public var resultCounts = ResultCountStore()
    public var learned: LearnedStore
    public var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    public var appName: (String) -> String? = { _ in nil }
    public var takeRenameNotice: (Composer.ReplyMessages) -> String? = { _ in nil }

    public var noteDestination: (NoteSettings) -> any NoteDestination = { _ in NoDestination() }
    public var noteSaved: @Sendable (SavedNoteRef) -> Void = { _ in }
    public var parseReminder: (String) -> ReminderDraft = { ReminderParser().parse($0, now: Platform.current.clock.now) }
    public var addReminder: @Sendable (ReminderDraft) async throws -> Void = { _ in throw SessionServicesError.unsupported }
    public var reminderRemark: @Sendable (ReminderDraft) -> String? = { _ in nil }
    public var loadContacts: @Sendable () async -> [Contact]? = { nil }
    public var cachedContacts: () -> [Contact]? = { nil }
    public var messageSender: any MessageSender = NoMessageSender()

    public var suggestions = SuggestionsServices()

    public var clipboardHistory = ClipboardHistoryServices()

    public var reportTrace = ReportTraceRecorder()
    public var recentProblems: () -> [String] = { [] }
    public var reportScreenshot: (_ typed: Bool) -> ReportScreenshot = { _ in .none }
    public var sendReport: ReportDelivery.Send = { _ in throw SessionServicesError.unsupported }

    public init(converter: Converter = Converter(), loadSettings: @escaping () -> Config = { .default }) {
        self.converter = converter
        self.loadSettings = loadSettings
        learned = LearnedStore(file: nil, autocomplete: autocomplete, temperature: TemperatureSupport(file: nil))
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
