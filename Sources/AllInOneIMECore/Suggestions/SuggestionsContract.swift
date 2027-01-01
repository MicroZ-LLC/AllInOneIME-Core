import Foundation

public struct CompletionSource: Equatable, Hashable, Sendable {
    public enum Compare: String, Equatable, Hashable, Sendable {
        case prefix, exact
    }

    public var name: String
    public var title: LocalizedText
    public var prefix: String?
    public var minChars: Int
    public var compare: Compare
    public var list: Bool
    public var refresh: TimeInterval
    public var query: Bool
    public var queryMinChars: Int
    public var insert: CompletionInsert

    public init(
        name: String, title: LocalizedText, prefix: String? = nil, minChars: Int? = nil, compare: Compare? = nil,
        list: Bool = false, refresh: TimeInterval = 3600, query: Bool = false, queryMinChars: Int = 3,
        insert: CompletionInsert = .standard
    ) {
        self.name = name
        self.title = title
        self.prefix = prefix
        self.minChars = minChars ?? (prefix == nil ? 3 : 1)
        self.compare = compare ?? (prefix == nil ? .exact : .prefix)
        self.list = list
        self.refresh = refresh
        self.query = query
        self.queryMinChars = queryMinChars
        self.insert = insert
    }
}

public struct CompletionInsert: Equatable, Hashable, Sendable {
    public enum Templates: Equatable, Hashable, Sendable {
        case templates([String])
        case off
    }

    public var `default`: Templates
    public var chat: Templates?
    public var terminal: Templates?

    public init(default: Templates, chat: Templates? = nil, terminal: Templates? = nil) {
        self.default = `default`
        self.chat = chat
        self.terminal = terminal
    }

    public static let standard = CompletionInsert(default: .templates(["{arg}"]))
}

public struct PluginPreference: Equatable, Hashable, Sendable {
    public enum Kind: String, Equatable, Hashable, Sendable {
        case text
        case password
    }

    public var name: String
    public var kind: Kind
    public var title: LocalizedText
    public var placeholder: String?
    public var defaultValue: String?

    public init(name: String, kind: Kind, title: LocalizedText, placeholder: String? = nil, defaultValue: String? = nil) {
        self.name = name
        self.kind = kind
        self.title = title
        self.placeholder = placeholder
        self.defaultValue = defaultValue
    }
}

public struct CompletionRefusal: Equatable, Hashable, Sendable {
    public var name: String?
    public var reason: String

    public init(name: String?, reason: String) {
        self.name = name
        self.reason = reason
    }
}

extension CompletionSource {
    public func inactiveReason(_ config: Config) -> String? {
        guard config.commandTriggerOn, isShadowed(by: config.commandTrigger) else { return nil }
        let trigger = config.commandTrigger
        return tr(
            "\(trigger) 是魔法键，打 \(trigger) 会打开命令列表，所以这个补全不会出现（在「打字」里换一个魔法键就行）",
            "\(trigger) is the magic key: typing it opens the command list, so these completions can't show (pick another magic key in Typing)"
        )
    }
}

extension CompletionSource {
    public func isShadowed(by trigger: String) -> Bool {
        prefix?.first.map { String($0) == trigger } ?? false
    }
}

public struct CompletionItem: Codable, Equatable, Hashable, Sendable {
    public var match: String
    public var title: String?
    public var subtitle: String?
    public var arg: String?
    public var variables: [String: String]?

    public init(
        match: String, title: String? = nil, subtitle: String? = nil, arg: String? = nil,
        variables: [String: String]? = nil
    ) {
        self.match = match
        self.title = title
        self.subtitle = subtitle
        self.arg = arg
        self.variables = variables
    }
}

public struct CompletionList: Codable, Equatable, Sendable {
    public var items: [CompletionItem]
    public var fetchedAt: Double?

    public init(items: [CompletionItem], fetchedAt: Double? = nil) {
        self.items = items
        self.fetchedAt = fetchedAt
    }

    public static let maxItems = 20_000
    public static let maxBytes = 4 << 20
}

public struct CompletionContext: Equatable, Sendable {
    public var source: String
    public var preferences: [String: String]
    public var language: Language

    public init(source: String, preferences: [String: String], language: Language) {
        self.source = source
        self.preferences = preferences
        self.language = language
    }
}

public struct CompletionCall: Equatable, Sendable {
    public var plugin: InstalledPlugin
    public var source: CompletionSource
    public var context: CompletionContext
    public var timeout: TimeInterval
    public var hosts: [String]
    public var scriptSHA256: String?

    public init(
        plugin: InstalledPlugin, source: CompletionSource, context: CompletionContext, timeout: TimeInterval,
        hosts: [String] = [], scriptSHA256: String? = nil
    ) {
        self.plugin = plugin
        self.source = source
        self.context = context
        self.timeout = timeout
        self.hosts = hosts
        self.scriptSHA256 = scriptSHA256
    }
}

public protocol CompletionRuntime: Sendable {
    func load(_ call: CompletionCall) async throws -> Data
    func query(_ text: String, _ call: CompletionCall) async throws -> Data
}

public struct CompletionSourceApproval: Codable, Equatable, Hashable, Sendable {
    public struct Terms: Codable, Equatable, Hashable, Sendable {
        public var prefix: String?
        public var queryMinChars: Int
        public var compare: CompletionSource.Compare

        public init(_ source: CompletionSource) {
            prefix = source.prefix
            queryMinChars = source.queryMinChars
            compare = source.compare
        }
    }

    public var plugin: String
    public var source: String
    public var hosts: [String]
    public var query: Bool
    public var scriptSHA256: String
    public var terms: Terms?
    public var lapsed: Bool

    public init(
        plugin: String, source: String, hosts: [String], query: Bool, scriptSHA256: String, terms: Terms? = nil,
        lapsed: Bool = false
    ) {
        self.plugin = plugin
        self.source = source
        self.hosts = hosts
        self.query = query
        self.scriptSHA256 = scriptSHA256
        self.terms = terms
        self.lapsed = lapsed
    }

    private enum CodingKeys: String, CodingKey {
        case plugin, source, hosts, query, scriptSHA256, terms, lapsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plugin = try c.decode(String.self, forKey: .plugin)
        source = try c.decode(String.self, forKey: .source)
        hosts = try c.decode([String].self, forKey: .hosts)
        query = try c.decode(Bool.self, forKey: .query)
        scriptSHA256 = try c.decode(String.self, forKey: .scriptSHA256)
        terms = try c.decodeIfPresent(Terms.self, forKey: .terms)
        lapsed = try c.decodeIfPresent(Bool.self, forKey: .lapsed) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(plugin, forKey: .plugin)
        try c.encode(source, forKey: .source)
        try c.encode(hosts, forKey: .hosts)
        try c.encode(query, forKey: .query)
        try c.encode(scriptSHA256, forKey: .scriptSHA256)
        try c.encodeIfPresent(terms, forKey: .terms)
        if lapsed { try c.encode(true, forKey: .lapsed) }
    }
}

extension CompletionSource.Compare: Codable {}

public struct SuggestionsSettings: Equatable, Sendable {
    public var master: Bool?
    public var apps: [String: Bool]
    public var enabled: [CompletionSourceApproval]
    public var off: [CompletionSourceKey]
    public var refreshes: [CompletionSourceRefresh]
    public var commands: [CustomCommand]
    public var insert: SuggestionsInsert?
    public var appInserts: [String: SuggestionsInsert]

    public init(
        master: Bool? = nil, apps: [String: Bool] = [:], enabled: [CompletionSourceApproval] = [],
        refreshes: [CompletionSourceRefresh] = [], commands: [CustomCommand] = [], insert: SuggestionsInsert? = nil,
        appInserts: [String: SuggestionsInsert] = [:], off: [CompletionSourceKey] = []
    ) {
        self.master = master
        self.apps = apps
        self.enabled = enabled
        self.off = off
        self.refreshes = refreshes
        self.commands = commands
        self.insert = insert
        self.appInserts = appInserts
    }
}

public struct CompletionSourceRefresh: Codable, Equatable, Hashable, Sendable {
    public var plugin: String
    public var source: String
    public var requested: Date

    public init(plugin: String, source: String, requested: Date) {
        self.plugin = plugin
        self.source = source
        self.requested = requested
    }
}

public struct SuggestionPick: Codable, Equatable, Hashable, Sendable {
    public var plugin: String
    public var source: String
    public var match: String

    public init(plugin: String, source: String, match: String) {
        self.plugin = plugin
        self.source = source
        self.match = match
    }
}

public struct CompletionSourceStatus: Equatable, Sendable {
    public var plugin: String
    public var source: String
    public var items: Int
    public var refreshed: Date?
    public var error: String?
    public var paused: Bool

    public init(plugin: String, source: String, items: Int, refreshed: Date?, error: String?, paused: Bool) {
        self.plugin = plugin
        self.source = source
        self.items = items
        self.refreshed = refreshed
        self.error = error
        self.paused = paused
    }
}

extension CompletionSourceKey {
    public static let customCommands = "custom-commands"

    public init(command name: String) {
        self.init(plugin: Self.customCommands, source: name.lowercased())
    }

    public var isCustomCommand: Bool { plugin == Self.customCommands }
}

public protocol CommandCompletionRuntime: Sendable {
    func list(_ command: CustomCommand) async throws -> Data
    func query(_ text: String, _ command: CustomCommand) async throws -> Data
}

public struct CodingLanguagePack: Codable, Equatable, Sendable {
    public struct Snippet: Codable, Equatable, Sendable {
        public var trigger: String
        public var body: String
        public var title: String?

        public init(trigger: String, body: String, title: String? = nil) {
            self.trigger = trigger
            self.body = body
            self.title = title
        }
    }

    public var language: String
    public var title: String
    public var version: String
    public var keywords: [String]
    public var builtins: [String]?
    public var snippets: [Snippet]

    public init(
        language: String, title: String, version: String, keywords: [String], builtins: [String]? = nil,
        snippets: [Snippet]
    ) {
        self.language = language
        self.title = title
        self.version = version
        self.keywords = keywords
        self.builtins = builtins
        self.snippets = snippets
    }
}

public struct SuggestionsServices {
    @Wired public var store: SuggestionsStore
    @Wired public var runtime: any CompletionRuntime
    public var commandRuntime: any CommandCompletionRuntime
    public var extensionRuntime: any ExtensionCompletionRuntime
    @Wired public var settings: () -> SuggestionsSettings
    @Wired public var settingsValid: () -> Bool
    public var now: @Sendable () -> Date
    @Wired public var cacheFolder: URL?
    @Wired public var preferences: @Sendable (InstalledPlugin) -> [String: String]
    @Wired public var codingPacks: () -> [CodingLanguagePack]
    @Wired public var translateAsYouType: () -> Bool
    @Wired public var setTranslateAsYouType: (Bool) -> Void
    @Wired public var loadPicks: () -> [SuggestionPick]
    @Wired public var recordPick: (SuggestionPick) -> Void
    @Wired public var reportStatus: @Sendable (CompletionSourceStatus) -> Void
    @Wired public var approvalsLapsed: ([CompletionSourceApproval]) -> Void
    @Wired public var approvalsFollowed: ([CompletionSourceApproval]) -> Void
    @Wired public var extensionSourcesFolder: URL
    @Wired public var pointer: () -> CGPoint
    @Wired public var stickyKeys: () -> Bool
    @Wired public var shiftHeld: () -> Bool
    @Wired public var shiftDown: () -> Bool
    @Wired public var holdHint: () -> String?

    public init() {
        store = SuggestionsStore()
        runtime = NoCompletionRuntime()
        commandRuntime = CommandCompletionRunner()
        extensionRuntime = ExtensionCompletionRunner()
        settings = { SuggestionsSettings() }
        settingsValid = { true }
        now = { Date() }
        cacheFolder = nil
        preferences = { _ in [:] }
        codingPacks = { [] }
        translateAsYouType = { false }
        setTranslateAsYouType = { _ in }
        loadPicks = { [] }
        recordPick = { _ in }
        reportStatus = { _ in }
        approvalsLapsed = { _ in }
        approvalsFollowed = { _ in }
        extensionSourcesFolder = ExtensionSources.directory
        pointer = TranslateMode.ShiftHold.noPointer
        stickyKeys = { false }
        shiftHeld = { true }
        shiftDown = { false }
        holdHint = { nil }
    }
}

public struct NoCompletionRuntime: CompletionRuntime {
    public init() {}
    public func load(_ call: CompletionCall) async throws -> Data { throw SessionServicesError.unsupported }
    public func query(_ text: String, _ call: CompletionCall) async throws -> Data { throw SessionServicesError.unsupported }
}
