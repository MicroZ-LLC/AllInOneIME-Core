import Foundation

public struct Command: Hashable, Sendable {
    public let name: String
    public let kind: Kind
    public let custom: CustomCommand?
    public let plugin: InstalledPlugin?
    public let script: ScriptCommand?
    public let bundle: String?
    public let snippet: SnippetTemplate?
    public let preset: PresetCommand?
    public let presetSummary: String?

    public enum Kind: Equatable, Sendable {
        case convert
        case generate
        case terminal
        case search
        case run
        case agents
        case settings
        case note
        case reminder
        case link
        case message
        case report
        case snippet
    }

    init(name: String, kind: Kind, custom: CustomCommand? = nil, plugin: InstalledPlugin? = nil, script: ScriptCommand? = nil,
         bundle: String? = nil, preset: PresetCommand? = nil, presetSummary: String? = nil) {
        (self.name, self.kind, self.preset, self.presetSummary) = (name, kind, preset, presetSummary)
        (self.custom, self.plugin, self.script, self.bundle) = (custom, plugin, script, bundle)
        snippet = kind == .snippet ? SnippetTemplate.parse(custom?.text ?? "") : nil
    }

    public var snippetRowText: String? {
        guard kind == .snippet, let custom else { return nil }
        if let summary = custom.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty { return summary }
        let text = (custom.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let line = text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ↵ ")
        return line.count > Self.rowTextLength ? String(line.prefix(Self.rowTextLength)) + "…" : line
    }

    public static let rowTextLength = 40

    public static let improve = Command(name: "improve", kind: .convert, preset: .improve)
    public static let translate = Command(name: "translate", kind: .convert, preset: .translate)
    public static let question = Command(name: "question", kind: .generate)
    public static let reply = Command(name: "reply", kind: .generate)
    public static let agent = Command(name: "agent", kind: .terminal)
    public static let open = Command(name: "open", kind: .search)

    public static let note = Command(name: "note", kind: .note)
    public static let reminder = Command(name: "reminder", kind: .reminder)

    public static let js = Command(name: "js", kind: .run)

    public static let tasks = Command(name: "tasks", kind: .agents)

    public static let settings = Command(name: "settings", kind: .settings)

    public static let stats = Command(name: "stats", kind: .settings)

    public static let imessage = Command(name: "imessage", kind: .message)

    public static let reportIssue = Command(name: "reportissue", kind: .report)

    public static let edit = Command(name: "edit", kind: .generate)

    public static let builtins: [Command] = [.improve, .translate, .question, .agent, .open, .reply, .note, .reminder,
                                             .js, .tasks, .settings, .imessage, .reportIssue, .stats]

    public static let off: [Command] = []

    public var isCode: Bool { self == .js }

    public var runsCode: Bool { isCode || (custom != nil || script != nil) && kind == .run }

    public var typesLatin: Bool { self == .open || isCode || custom?.typesLatin == true || plugin?.manifest.typesLatin == true }

    public var program: String? { program(agent: .claude) }

    public func program(agent: AgentKind, custom agentCommand: [String] = []) -> String? {
        if self == .agent { return agent.program(custom: agentCommand) }
        if self == .imessage { return "/System/Applications/Messages.app" }
        guard let custom, custom.type == .run || custom.type == .terminal else { return nil }
        return custom.argv?.first
    }

    public var linkTemplate: String? {
        guard kind == .link else { return nil }
        return custom?.url ?? plugin?.manifest.url
    }

    public static func catalog(_ custom: [CustomCommand], plugins: [InstalledPlugin] = [],
                               scripts: [ScriptCommand] = [], snippets: [BundleSnippet] = [], hidden: [String] = [],
                               presets: [String: PresetOverride] = [:]) -> [Command] {
        let builtins = withPresets(presets, custom: custom, plugins: plugins.map(\.name))
        var taken = builtinNames.union(builtins.map(\.name))
        let fromPlugins = plugins.compactMap { plugin -> Command? in
            guard taken.insert(plugin.name).inserted else {
                if builtinNames.contains(plugin.name) { logHidden("plugin", plugin.name) }
                return nil
            }
            if plugin.hidesFromCommandList(hidden) { return nil }
            switch plugin.manifest.type {
            case .script:
                return Command(name: plugin.name, kind: .run, plugin: plugin)
            case .prompt:
                let definition = CustomCommand(name: plugin.name, type: .prompt, summary: plugin.manifest.summary?.en,
                                               prompt: plugin.manifest.prompt, ascii: plugin.manifest.ascii)
                return Command(name: plugin.name, kind: .generate, custom: definition, plugin: plugin)
            case .link:
                return Command(name: plugin.name, kind: .link, plugin: plugin)
            }
        }
        let all = builtins + fromPlugins + custom.compactMap { definition in
            let name = definition.name.lowercased()
            guard definition.isValid, taken.insert(name).inserted else {
                if definition.isValid, builtinNames.contains(name) { logHidden("custom command", name) }
                return nil
            }
            let kind: Kind
            switch definition.type {
            case .prompt: kind = .generate
            case .run: kind = .run
            case .terminal: kind = .terminal
            case .link: kind = .link
            case .snippet: kind = .snippet
            case .suggestions: return nil
            }
            return Command(name: name, kind: kind, custom: definition)
        } + extensionTier(scripts, snippets).compactMap { item in
            switch item {
            case let .script(script):
                guard let name = script.names.first(where: { taken.insert($0).inserted }), !script.hidesFromCommandList(hidden) else {
                    return nil
                }
                return Command(name: name, kind: .run, script: script)
            case let .snippet(snippet):
                return snippet.names.first { taken.insert($0).inserted }.map {
                    Command(name: $0, kind: .snippet, custom: snippet.definition, bundle: snippet.bundle)
                }
            }
        }
        return Platform.current.processes.canLaunch ? all : all.filter { !$0.needsChildProcess }
    }

    static let builtinNames = Set(builtins.map(\.name))
    static let offeredBuiltins = builtins.filter { !off.contains($0) }

    private enum Extension {
        case script(ScriptCommand)
        case snippet(BundleSnippet)

        var names: [String] {
            switch self {
            case let .script(script): return script.names
            case let .snippet(snippet): return snippet.names
            }
        }
    }

    private static func extensionTier(_ scripts: [ScriptCommand], _ snippets: [BundleSnippet]) -> [Extension] {
        guard !snippets.isEmpty else { return scripts.map(Extension.script) }
        let bundled = scripts.prefix { $0.source.bundleName != nil }
        return bundled.map(Extension.script) + snippets.map(Extension.snippet) + scripts.dropFirst(bundled.count).map(Extension.script)
    }

    public var needsChildProcess: Bool {
        isCode || kind == .run && (custom != nil || script != nil || plugin != nil)
    }

    public static func hiddenScripts(_ scripts: [ScriptCommand], custom: [CustomCommand], plugins: [InstalledPlugin] = [],
                                     snippets: [BundleSnippet] = []) -> [(script: ScriptCommand, owner: ScriptCommand.Owner)] {
        hiddenExtensions(scripts, custom: custom, plugins: plugins, snippets: snippets).scripts
    }

    public static func hiddenSnippets(_ snippets: [BundleSnippet], scripts: [ScriptCommand], custom: [CustomCommand],
                                      plugins: [InstalledPlugin] = []) -> [(snippet: BundleSnippet, owner: ScriptCommand.Owner)] {
        hiddenExtensions(scripts, custom: custom, plugins: plugins, snippets: snippets).snippets
    }

    private static func hiddenExtensions(_ scripts: [ScriptCommand], custom: [CustomCommand], plugins: [InstalledPlugin],
                                         snippets: [BundleSnippet])
        -> (scripts: [(script: ScriptCommand, owner: ScriptCommand.Owner)], snippets: [(snippet: BundleSnippet, owner: ScriptCommand.Owner)]) {
        var owners: [String: ScriptCommand.Owner] = [:]
        for command in builtins { owners[command.name] = .builtIn }
        for plugin in plugins where owners[plugin.name] == nil { owners[plugin.name] = .plugin }
        for definition in custom where definition.isValid && owners[definition.name.lowercased()] == nil {
            owners[definition.name.lowercased()] = .custom
        }
        var hidden: [(script: ScriptCommand, owner: ScriptCommand.Owner)] = []
        var hiddenSnippets: [(snippet: BundleSnippet, owner: ScriptCommand.Owner)] = []
        for item in extensionTier(scripts, snippets) {
            let owner: ScriptCommand.Owner
            switch item {
            case let .script(script): owner = .command(script.id)
            case let .snippet(snippet): owner = .snippet(snippet.id)
            }
            if let free = item.names.first(where: { owners[$0] == nil }) {
                owners[free] = owner
            } else if let owner = owners[item.names[0]] {
                switch item {
                case let .script(script): hidden.append((script, owner))
                case let .snippet(snippet): hiddenSnippets.append((snippet, owner))
                }
            }
        }
        return (hidden, hiddenSnippets)
    }

    private static let catalogLog = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "commands")
    private static let loggedHidden = Locked(initialState: Set<String>())

    private static func logHidden(_ kind: String, _ name: String) {
        guard loggedHidden.withLock({ $0.insert(kind + " " + name).inserted }) else { return }
        catalogLog.notice("\(kind) @\(name) is hidden: a built-in command has that name")
    }

    public static func parse(_ draft: String, in commands: [Command] = builtins,
                             trigger: String = "@") -> (command: Command, content: String)? {
        guard draft.hasPrefix(trigger), let space = draft.firstIndex(of: " ") else { return nil }
        let name = draft[draft.index(after: draft.startIndex)..<space].lowercased()
        guard let command = commands.first(where: { $0.name == name }) else { return nil }
        return (command, String(draft[draft.index(after: space)...]))
    }

    public static func matching(_ prefix: String, in commands: [Command] = builtins) -> [Command] {
        let prefix = prefix.lowercased()
        return commands.filter { $0.name.hasPrefix(prefix) }
    }
}

extension InstalledPlugin {
    public var hasSuggestions: Bool { !manifest.completions.isEmpty }

    public func hidesFromCommandList(_ hidden: [String]) -> Bool { hasSuggestions && hidden.contains(name) }
}

extension ScriptCommand {
    public var hasSuggestions: Bool {
        if case .success? = completion { return true }
        return false
    }

    public func hidesFromCommandList(_ hidden: [String]) -> Bool { hasSuggestions && hidden.contains(id) }
}

extension Config {
    public func showsInCommandList(_ id: String) -> Bool { !hiddenFromCommandList.contains(id) }

    public mutating func setShownInCommandList(_ id: String, _ shown: Bool) {
        hiddenFromCommandList.removeAll { $0 == id }
        if !shown { hiddenFromCommandList.append(id) }
    }
}

public struct CustomCommand: Codable, Hashable, Sendable {
    public enum CommandType: String, Codable, Sendable {
        case prompt, run, terminal, link, snippet, suggestions
    }

    public var name: String
    public var type: CommandType
    public var summary: String?
    public var prompt: String?
    public var argv: [String]?
    public var stdin: String?
    public var ascii: Bool?
    public var timeoutSeconds: Double?
    public var icon: String?
    public var color: String?
    public var url: String?
    public var text: String?
    public var prefix: String?
    public var minChars: Int?
    public var compare: String?
    public var refresh: String?
    public var query: Bool?
    public var queryMinChars: Int?
    public var insert: AIConfig.JSONValue?

    public init(name: String, type: CommandType, summary: String? = nil, prompt: String? = nil,
                argv: [String]? = nil, stdin: String? = nil, ascii: Bool? = nil, timeoutSeconds: Double? = nil,
                icon: String? = nil, color: String? = nil, url: String? = nil, text: String? = nil,
                prefix: String? = nil, minChars: Int? = nil, compare: String? = nil, refresh: String? = nil,
                query: Bool? = nil, queryMinChars: Int? = nil, insert: AIConfig.JSONValue? = nil) {
        self.name = name
        self.type = type
        self.summary = summary
        self.prompt = prompt
        self.argv = argv
        self.stdin = stdin
        self.ascii = ascii
        self.timeoutSeconds = timeoutSeconds
        self.icon = icon
        self.color = color
        self.url = url
        self.text = text
        self.prefix = prefix
        self.minChars = minChars
        self.compare = compare
        self.refresh = refresh
        self.query = query
        self.queryMinChars = queryMinChars
        self.insert = insert
    }

    public static let placeholder = "{input}"
    public static let defaultTimeout: Double = 10

    public var isValid: Bool {
        guard !name.isEmpty, name.count <= 24, name.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        switch type {
        case .prompt: return !(prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .run, .terminal: return !(argv?.first ?? "").isEmpty
        case .link: return LinkTemplate.problem(url) == nil
        case .snippet: return Self.snippetProblem(text) == nil
        case .suggestions: return !(argv?.first ?? "").isEmpty && (try? suggestionSource?.get()) != nil
        }
    }

    static func snippetProblem(_ text: String?) -> Problem? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .emptyText }
        return SnippetTemplate.parse(text).cursorCount > 1 ? .twoCursors : nil
    }

    public var typesLatin: Bool { ascii ?? Self.typesLatinByDefault(type) }

    public static func typesLatinByDefault(_ type: CommandType) -> Bool { type == .run || type == .terminal }

    public var timeout: Double { (timeoutSeconds ?? Self.defaultTimeout).held(in: 0.1...TimeInterval.longestOutsideTime) }

    public func arguments(for input: String) -> [String] {
        let text = substituted(input)
        return (argv ?? []).map { $0.replacingOccurrences(of: Self.placeholder, with: text) }
    }

    public func standardInput(for input: String) -> String? {
        let text = substituted(input)
        return stdin.map { $0.replacingOccurrences(of: Self.placeholder, with: text) }
    }

    public static func halfWidth(_ text: String) -> String {
        String(text.flatMap { halfWidths[$0].map(Array.init) ?? [$0] })
    }

    private static let halfWidths: [Character: String] = [
        "（": "(", "）": ")", "【": "[", "】": "]", "「": "\"", "」": "\"", "『": "'", "』": "'",
        "“": "\"", "”": "\"", "‘": "'", "’": "'", "，": ",", "。": ".", "：": ":", "；": ";",
        "！": "!", "？": "?", "《": "<", "》": ">", "、": "\\", "～": "~", "｜": "|", "＝": "=",
        "＋": "+", "－": "-", "＊": "*", "／": "/", "＃": "#", "＄": "$", "％": "%", "＆": "&",
        "＠": "@", "｛": "{", "｝": "}", "［": "[", "］": "]", "＜": "<", "＞": ">", "…": "...",
        "·": "`", "　": " ",
    ]
}

extension CustomCommand {
    public func shownName(trigger: String) -> String { type == .suggestions ? name : trigger + name }

    public enum Problem: Equatable, Sendable {
        case emptyName
        case nameNotLetters
        case nameTaken
        case emptyPrompt
        case emptyCommand
        case unbalancedQuote
        case link(LinkTemplate.Problem)
        case emptyText
        case twoCursors
        case badPrefix
        case prefixIsMagicKey(String)
        case badTemplate
        case timeoutTooLong
        case suggestions(String)
    }

    public func problem(among others: [CustomCommand], plugins: [String] = [], unread: [String] = [],
                        trigger: String = "@") -> Problem? {
        let name = name.lowercased()
        if name.isEmpty { return .emptyName }
        if !name.allSatisfy({ $0.isASCII && $0.isLetter }) || name.count > 24 { return .nameNotLetters }
        if Command.builtins.contains(where: { $0.name == name }) || plugins.contains(name)
            || others.contains(where: { $0.name.lowercased() == name }) || unread.contains(where: { $0.lowercased() == name }) {
            return .nameTaken
        }
        switch type {
        case .prompt:
            if (prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyPrompt }
        case .run, .terminal:
            if (argv?.first ?? "").isEmpty { return .emptyCommand }
        case .link:
            if let problem = LinkTemplate.problem(url) { return .link(problem) }
        case .snippet:
            if let problem = Self.snippetProblem(text) { return problem }
        case .suggestions:
            if (argv?.first ?? "").isEmpty { return .emptyCommand }
            if let problem = suggestionProblem(trigger: trigger) { return problem }
        }
        return nil
    }

    public func kept(as type: CommandType) -> CustomCommand {
        var c = CustomCommand(name: name, type: type, summary: summary, icon: icon, color: color)
        guard type == self.type else { return c }
        switch type {
        case .prompt: (c.prompt, c.ascii) = (prompt, ascii)
        case .run: (c.argv, c.stdin, c.ascii, c.timeoutSeconds) = (argv, stdin, ascii, timeoutSeconds)
        case .terminal: (c.argv, c.ascii) = (argv, ascii)
        case .link: (c.url, c.ascii) = (url, ascii)
        case .snippet: (c.text, c.ascii) = (text, ascii)
        case .suggestions:
            (c.argv, c.timeoutSeconds, c.prefix, c.minChars, c.compare) = (argv, timeoutSeconds, prefix, minChars, compare)
            (c.refresh, c.query, c.queryMinChars, c.insert) = (refresh, query, queryMinChars, insert)
        }
        return c
    }

    public static func others(than original: String?, in list: [CustomCommand]) -> [CustomCommand] {
        guard let original = original?.lowercased() else { return list }
        return list.filter { $0.name.lowercased() != original }
    }

    public static func saving(_ command: CustomCommand, as original: String?, in list: [CustomCommand],
                              shown: CustomCommand? = nil) -> [CustomCommand]? {
        let name = command.name.lowercased()
        guard !others(than: original, in: list).contains(where: { $0.name.lowercased() == name }) else { return nil }
        var out = list
        if let original, let index = index(of: original, shown: shown, in: out) {
            out[index] = command
        } else {
            out.append(command)
        }
        return out
    }

    public static func removing(_ name: String, from list: [CustomCommand], shown: CustomCommand? = nil) -> [CustomCommand] {
        guard let index = index(of: name, shown: shown, in: list) else { return list }
        var out = list
        out.remove(at: index)
        return out
    }

    static func index(of name: String, shown: CustomCommand?, in list: [CustomCommand]) -> Int? {
        let name = name.lowercased()
        if let shown, shown.name.lowercased() == name, let index = list.firstIndex(of: shown) { return index }
        return list.firstIndex { $0.name.lowercased() == name }
    }

    public enum LineRules: Sendable {
        case shell
        case windows

        public init(_ platform: SettingsPlatform) { self = platform == .windows ? .windows : .shell }
    }

    public static func commandLine(_ argv: [String], rules: LineRules = .shell) -> String {
        guard rules == .windows else {
            return argv.map { arg in
                guard arg.isEmpty || arg.contains(where: { " \t\"'\\".contains($0) }) else { return arg }
                return "\"" + arg.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
            }.joined(separator: " ")
        }
        return argv.enumerated().map { index, arg in
            let plain = !arg.isEmpty && !arg.unicodeScalars.contains { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\u{0B}" || $0 == "\"" }
            if plain { return arg }
            if index == 0 { return "\"" + arg + "\"" }
            var out = "\""
            var backslashes = 0
            for scalar in arg.unicodeScalars {
                if scalar == "\\" {
                    backslashes += 1
                } else {
                    if scalar == "\"" { out += String(repeating: "\\", count: backslashes + 1) }
                    backslashes = 0
                }
                out.unicodeScalars.append(scalar)
            }
            return out + String(repeating: "\\", count: backslashes) + "\""
        }.joined(separator: " ")
    }

    public static func arguments(fromCommandLine line: String, rules: LineRules = .shell) -> [String]? {
        if rules == .windows { return windowsArguments(line) }
        var args: [String] = []
        var current = ""
        var inArgument = false
        var quote: Character?
        var escaped = false
        for c in line {
            if escaped {
                current.append(c)
                escaped = false
                continue
            }
            if c == "\\", quote != "'" {
                escaped = true
                inArgument = true
                continue
            }
            if let q = quote {
                if c == q { quote = nil } else { current.append(c) }
                continue
            }
            if c == "\"" || c == "'" {
                quote = c
                inArgument = true
            } else if c == " " || c == "\t" {
                if inArgument { args.append(current) }
                current = ""
                inArgument = false
            } else {
                current.append(c)
                inArgument = true
            }
        }
        if quote != nil || escaped { return nil }
        if inArgument { args.append(current) }
        return args
    }

    private static func windowsArguments(_ line: String) -> [String]? {
        func isBlank(_ c: Unicode.Scalar) -> Bool { c == " " || c == "\t" }
        var rest = Array(line.unicodeScalars)[...]
        while let c = rest.first, isBlank(c) { rest = rest.dropFirst() }
        guard !rest.isEmpty else { return [] }
        var program = String.UnicodeScalarView()
        if rest.first == "\"" {
            rest = rest.dropFirst()
            var closed = false
            while let c = rest.popFirst() {
                if c == "\"" {
                    closed = true
                    break
                }
                program.append(c)
            }
            guard closed else { return nil }
        } else {
            while let c = rest.first, !isBlank(c) {
                program.append(c)
                rest = rest.dropFirst()
            }
        }
        var args = [String(program)]
        while let c = rest.first, isBlank(c) { rest = rest.dropFirst() }
        guard !rest.isEmpty else { return args }
        var current = String.UnicodeScalarView()
        var quotes = 0, backslashes = 0
        while let c = rest.first {
            if isBlank(c), quotes == 0 {
                args.append(String(current))
                current = String.UnicodeScalarView()
                backslashes = 0
                while let blank = rest.first, isBlank(blank) { rest = rest.dropFirst() }
                if rest.isEmpty { return args }
                continue
            }
            rest = rest.dropFirst()
            if c == "\\" {
                current.append(c)
                backslashes += 1
                continue
            }
            guard c == "\"" else {
                current.append(c)
                backslashes = 0
                continue
            }
            if backslashes % 2 == 0 {
                current.removeLast(backslashes / 2)
                quotes += 1
            } else {
                current.removeLast(backslashes / 2 + 1)
                current.append("\"")
            }
            backslashes = 0
            while rest.first == "\"" {
                rest = rest.dropFirst()
                quotes += 1
                if quotes == 3 {
                    current.append("\"")
                    quotes = 0
                }
            }
            if quotes == 2 { quotes = 0 }
        }
        guard quotes == 0 else { return nil }
        args.append(String(current))
        return args
    }
}

public struct SearchResult: Equatable, Sendable {
    public var name: String
    public var path: String
    public var isFolder: Bool
    public var detail: String?
    public var matchedContent: Bool
    public var chineseName: String?
    public var reveals: Bool
    public var bundleID: String?

    public init(name: String, path: String, isFolder: Bool = false, detail: String? = nil, matchedContent: Bool = false,
                chineseName: String? = nil, reveals: Bool = false) {
        (self.name, self.path) = (name, path)
        self.isFolder = isFolder
        self.detail = detail
        self.matchedContent = matchedContent
        self.chineseName = chineseName
        self.reveals = reveals
    }

    public static let agentPrefix = "claude-agent:"
    public var agentID: String? { path.hasPrefix(Self.agentPrefix) ? String(path.dropFirst(Self.agentPrefix.count)) : nil }

    public var webURL: URL? {
        let scheme = path.prefix(9).lowercased()
        guard ["http://", "https://", "claude://", "codex://"].contains(where: scheme.hasPrefix) else { return nil }
        return URL(string: path)
    }
}
