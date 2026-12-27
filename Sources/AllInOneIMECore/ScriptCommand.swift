import Foundation

public struct ScriptCommand: Hashable, Sendable {
    public static let protocolVersion = 1

    public enum Source: Hashable, Sendable, Comparable {
        case bundle(String)
        case script
        case raycast

        var rank: Int {
            switch self {
            case .bundle: return 0
            case .script: return 1
            case .raycast: return 2
            }
        }

        public static func < (a: Source, b: Source) -> Bool { a.rank < b.rank }

        public var bundleName: String? {
            if case let .bundle(name) = self { return name }
            return nil
        }
    }

    public enum Origin: Hashable, Sendable {
        case added
        case found
        case extensionSource
    }

    public enum Input: String, Hashable, Sendable {
        case none
        case optional
        case required
    }

    public enum Output: String, Hashable, Sendable, CaseIterable {
        case insert
        case show
        case list
        case silent
    }

    public enum Icon: Hashable, Sendable {
        case emoji(String)
        case symbol(String)
        case image(URL)
    }

    public struct Argument: Hashable, Sendable {
        public enum Kind: String, Hashable, Sendable {
            case text, password, dropdown
        }

        public struct Choice: Hashable, Sendable {
            public var title: String
            public var value: String

            public init(title: String, value: String) {
                self.title = title
                self.value = value
            }
        }

        public var kind: Kind
        public var placeholder: String
        public var optional: Bool
        public var percentEncoded: Bool
        public var choices: [Choice]

        public init(
            kind: Kind = .text, placeholder: String = "", optional: Bool = false, percentEncoded: Bool = false,
            choices: [Choice] = []
        ) {
            self.kind = kind
            self.placeholder = placeholder
            self.optional = optional
            self.percentEncoded = percentEncoded
            self.choices = choices
        }
    }

    public struct Status: Hashable, Sendable {
        public var launch: [String]
        public var refresh: TimeInterval
        public var isSelf: Bool

        public static let minimumRefresh: TimeInterval = 10
        public static let defaultRefresh: TimeInterval = 60
        public static let timeout: Double = 5
    }

    public enum Problem: Error, Hashable, Sendable {
        case missing(String)
        case newerProtocol(Int)
        case badValue(key: String, value: String)
        case badArgument(Int)
        case notRunnable
        case noName
        case notForMac
        case badBundle(BundleProblem)
        case bundleTaken
        case nameTaken(String, by: Owner)
        case brokenLink
        case notExecutable
        case quarantined
    }

    public enum BundleProblem: Hashable, Sendable {
        case notJSON
        case badName
        case noCommands
        case badPreference
        case tooLarge
    }

    public enum Owner: Hashable, Sendable {
        case builtIn, plugin, custom
        case command(String)
        case snippet(String)
    }

    public enum ArgumentProblem: Error, Equatable, Sendable {
        case missing([String])
        case notAChoice(String, [String])
    }

    public var id: String
    public var source: Source
    public var origin: Origin = .added
    public var file: URL
    public var name: String
    public var alias: String?
    public var title: String { didSet { searchTerms = Self.terms(title, keywords) } }
    public var description: String?
    public var group: String?
    public var keywords: [String] { didSet { searchTerms = Self.terms(title, keywords) } }
    public private(set) var searchTerms: [String]
    public var icon: Icon?
    public var input: Input
    public var arguments: [Argument]
    public var output: Output
    public var background: Bool
    public var status: Status?
    public var runsStatus: Bool { status != nil && origin != .found }
    public var confirm: Bool
    public var timeout: Double
    public var queryDelay: Double
    public var directory: URL
    public var extensionDirectory: URL
    public var launch: [String]
    public var completion: Result<CompletionSource, CompletionRefusal>?

    public init(
        id: String? = nil, source: Source = .script, file: URL, name: String, alias: String? = nil, title: String? = nil,
        description: String? = nil, group: String? = nil, keywords: [String] = [], icon: Icon? = nil,
        input: Input = .required, arguments: [Argument] = [Argument()], output: Output = .insert,
        background: Bool = false, status: Status? = nil, confirm: Bool = false, timeout: Double? = nil,
        queryDelay: Double = Self.defaultQueryDelay, directory: URL? = nil, extensionDirectory: URL? = nil,
        launch: [String]? = nil, completion: Result<CompletionSource, CompletionRefusal>? = nil
    ) {
        self.id = id ?? file.path
        self.source = source
        self.file = file
        self.name = name
        self.alias = alias
        self.title = title ?? name
        self.description = description
        self.group = group
        self.keywords = keywords
        self.searchTerms = Self.terms(title ?? name, keywords)
        self.icon = icon
        self.input = input
        self.arguments = input == .none ? [] : arguments
        self.output = output
        self.background = background
        self.status = status
        self.confirm = confirm
        self.timeout = timeout ?? (background ? Self.backgroundTimeout : Self.defaultTimeout)
        self.queryDelay = queryDelay
        self.directory = directory ?? file.deletingLastPathComponent()
        self.extensionDirectory = extensionDirectory ?? file.deletingLastPathComponent()
        self.launch = launch ?? [file.path]
        self.completion = completion
    }

    public static let defaultTimeout: Double = 10
    public static let backgroundTimeout: Double = 600
    public static let defaultQueryDelay: Double = 0.15
    public static let maxArguments = 3
    public static let maxNameLength = 24

    public var names: [String] { [name] + (alias.map { [$0] } ?? []) }

    public static func isValidName(_ name: String) -> Bool {
        guard let first = name.first, first.isASCII, first.isLowercase, name.count <= maxNameLength else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) }
    }

    public static func commandName(for file: URL) -> String {
        let kept = file.deletingPathExtension().lastPathComponent.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return String(kept.drop { !$0.isLetter }.prefix(maxNameLength))
    }

    public static func isTemplate(_ file: URL) -> Bool { file.lastPathComponent.contains(".template.") }

    static func terms(_ title: String, _ keywords: [String]) -> [String] {
        title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) + keywords.map { $0.lowercased() }
    }

    public var emoji: String? {
        if case let .emoji(emoji)? = icon { return emoji }
        return nil
    }

    static func isEmoji(_ text: String) -> Bool {
        guard text.count == 1, let first = text.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || text.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0xFF }
    }
}

extension ScriptCommand {
    public enum FrontEnd: String, Hashable, Sendable {
        case native = "allinoneime"
        case raycast
    }

    public static func metadata(in text: String) -> (front: FrontEnd, keys: [String: String])? {
        var found: [FrontEnd: [String: String]] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            for front in [FrontEnd.native, .raycast] {
                guard let at = line.range(of: "@\(front.rawValue).") else { continue }
                let before = line[..<at.lowerBound]
                guard before.contains(where: { "#/-;%'*".contains($0) }),
                    before.allSatisfy({ $0.isWhitespace || "#/-;%'*".contains($0) })
                else { continue }
                let rest = line[at.upperBound...]
                let key = rest.prefix { $0.isLetter || $0.isNumber }
                let value = rest.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty, !value.isEmpty, found[front]?[String(key)] == nil else { continue }
                found[front, default: [:]][String(key)] = value
            }
        }
        if let keys = found[.native] { return (.native, keys) }
        if let keys = found[.raycast] { return (.raycast, keys) }
        return nil
    }

    static func nativeKeys(fromRaycast raycast: [String: String], folder: URL) -> Result<[String: String], Problem> {
        for key in ["schemaVersion", "title", "mode"] where raycast[key] == nil { return .failure(.missing(key)) }
        guard raycast["schemaVersion"] == "1" else { return .failure(.badValue(key: "schemaVersion", value: raycast["schemaVersion"]!)) }
        if let platform = raycast["platform"]?.lowercased(), !platform.contains("mac") { return .failure(.notForMac) }
        var keys = raycast.filter {
            [
                "schemaVersion", "title", "description", "icon", "currentDirectoryPath",
                "argument1", "argument2", "argument3",
            ].contains($0.key)
        }
        switch raycast["mode"]! {
        case "fullOutput": keys["output"] = "show"
        case "compact", "silent": keys["output"] = "silent"
        case "inline":
            keys["output"] = "silent"
            if let refresh = raycast["refreshTime"] {
                keys["status"] = "self"
                keys["statusRefresh"] = refresh
            }
        case let mode: return .failure(.badValue(key: "mode", value: mode))
        }
        if raycast["needsConfirmation"]?.lowercased() == "true" { keys["confirm"] = "true" }
        keys["group"] = raycast["packageName"] ?? folder.lastPathComponent
        if !(1...maxArguments).contains(where: { raycast["argument\($0)"] != nil }) { keys["input"] = "none" }
        return .success(keys)
    }

    public static func read(_ text: String, file: URL, executable: Bool) -> Result<ScriptCommand, Problem>? {
        read(metadata(in: text), firstLine: firstLine(of: text), file: file, executable: executable)
    }

    static func read(
        _ metadata: (front: FrontEnd, keys: [String: String])?, firstLine: String,
        file: URL, executable: Bool
    ) -> Result<ScriptCommand, Problem>? {
        guard let (front, found) = metadata else { return nil }
        var keys = found
        if front == .raycast {
            switch nativeKeys(fromRaycast: found, folder: file.deletingLastPathComponent()) {
            case let .success(mapped): keys = mapped
            case let .failure(problem): return .failure(problem)
            }
        }
        guard let launch = launch(for: file, firstLine: firstLine, executable: executable) else { return .failure(.notRunnable) }
        return make(keys, source: front == .raycast ? .raycast : .script, file: file, launch: launch)
    }

    static func firstLine(of text: String) -> String {
        String(text.prefix { $0 != "\n" && $0 != "\r" })
    }

    static func launch(for file: URL, firstLine: String, executable: Bool, binary: Bool = false) -> [String]? {
        #if os(Windows)
        let line = firstLine.hasPrefix("\u{FEFF}") ? String(firstLine.dropFirst()) : firstLine
        let script = ["bat", "cmd", "sh", "ps1", "py", "pyw"].contains(file.pathExtension.lowercased())
        return executable || script || line.hasPrefix("#!") ? [file.path] : nil
        #else
        if executable, binary { return [file.path] }
        let bom = firstLine.hasPrefix("\u{FEFF}")
        let line = bom ? String(firstLine.dropFirst()) : firstLine
        guard line.hasPrefix("#!") else { return executable ? ["/bin/sh", file.path] : nil }
        if executable, !bom { return [file.path] }
        let words = line.dropFirst(2).split(whereSeparator: \.isWhitespace).map(String.init)
        return words.isEmpty ? nil : words + [file.path]
        #endif
    }

    public static func make(
        _ keys: [String: String], source: Source, file: URL, launch: [String], id: String? = nil,
        extensionDirectory: URL? = nil
    ) -> Result<ScriptCommand, Problem> {
        func bad(_ key: String) -> Problem { .badValue(key: key, value: keys[key] ?? "") }
        func bool(_ key: String) -> Bool? {
            guard let value = keys[key]?.lowercased() else { return false }
            return value == "true" ? true : value == "false" ? false : nil
        }
        guard let version = keys["schemaVersion"] else { return .failure(.missing("schemaVersion")) }
        guard let number = Int(version), number >= 1 else { return .failure(bad("schemaVersion")) }
        guard number <= protocolVersion else { return .failure(.newerProtocol(number)) }

        let name = keys["name"]?.lowercased() ?? commandName(for: file)
        if keys["name"] != nil, !isValidName(name) { return .failure(bad("name")) }
        guard !name.isEmpty else { return .failure(.noName) }
        let alias = keys["alias"]?.lowercased()
        if let alias, !isValidName(alias) { return .failure(bad("alias")) }
        var output = Output.insert
        if let value = keys["output"] {
            guard let known = Output(rawValue: value) else { return .failure(bad("output")) }
            output = known
        }
        var declared: Input?
        if let value = keys["input"] {
            guard let known = Input(rawValue: value) else { return .failure(bad("input")) }
            declared = known
        }

        var arguments: [Argument] = []
        for n in 1...maxArguments {
            guard let json = keys["argument\(n)"] else { continue }
            guard arguments.count == n - 1, let argument = argument(json) else { return .failure(.badArgument(n)) }
            arguments.append(argument)
        }
        if arguments.isEmpty { arguments = [Argument()] }
        if declared == .optional {
            arguments = arguments.map {
                var a = $0; a.optional = true; return a
            }
        }
        if declared == .required, arguments.allSatisfy(\.optional) { arguments[0].optional = false }
        let input = declared ?? (arguments.allSatisfy(\.optional) ? .optional : .required)

        guard let background = bool("background") else { return .failure(bad("background")) }
        guard let confirm = bool("confirm") else { return .failure(bad("confirm")) }
        var timeout: Double?
        if let value = keys["timeout"] {
            guard let seconds = Double(value), seconds > 0 else { return .failure(bad("timeout")) }
            timeout = seconds
        }
        var queryDelay = defaultQueryDelay
        if let value = keys["queryDelay"] {
            guard let ms = Double(value), ms >= 0 else { return .failure(bad("queryDelay")) }
            queryDelay = ms / 1000
        }
        let folder = file.deletingLastPathComponent()
        let fromBundle: Bool
        if case .bundle = source { fromBundle = true } else { fromBundle = false }
        func anywhere(_ value: String) -> URL {
            let expanded = (value as NSString).expandingTildeInPath
            return (CorePaths.isAbsolute(expanded) ? URL(fileURLWithPath: expanded) : folder.appendingPathComponent(expanded))
                .standardizedFileURL
        }
        func path(_ value: String) -> URL? { fromBundle ? CorePaths.file(value, in: folder)?.standardizedFileURL : anywhere(value) }
        var status: Status?
        if let value = keys["status"] {
            var refresh = Status.defaultRefresh
            if let text = keys["statusRefresh"] {
                guard let seconds = duration(text) else { return .failure(bad("statusRefresh")) }
                refresh = max(seconds, Status.minimumRefresh)
            }
            if value == "self" || value == "true" {
                status = Status(launch: launch, refresh: refresh, isSelf: true)
            } else {
                guard var argv = CustomCommand.arguments(fromCommandLine: value), let program = argv.first else {
                    return .failure(bad("status"))
                }
                if program.contains(where: CorePaths.isSeparator)
                    || FileManager.default.fileExists(atPath: folder.appendingPathComponent(program).path)
                {
                    guard let url = path(program) else { return .failure(bad("status")) }
                    argv[0] = url.path
                }
                status = Status(launch: argv, refresh: refresh, isSelf: false)
            }
        }
        var icon: Icon?
        if let value = keys["icon"] {
            let images = ["png", "jpg", "jpeg", "gif", "tiff", "icns", "pdf", "heic"]
            if isEmoji(value) {
                icon = .emoji(value)
            } else if value.contains("://") {
                icon = nil
            } else if images.contains((value as NSString).pathExtension.lowercased()) {
                guard let url = path(value) else { return .failure(bad("icon")) }
                icon = .image(url)
            } else {
                icon = .symbol(value)
            }
        }
        var directory: URL?
        if let value = keys["currentDirectoryPath"] {
            if fromBundle, !value.hasPrefix("~"), !CorePaths.isAbsolute(value) {
                let itself = CorePaths.isPlainRelative(value) && CorePaths.components(value).allSatisfy { $0 == "." }
                guard let url = itself ? folder.standardizedFileURL : path(value) else { return .failure(bad("currentDirectoryPath")) }
                directory = url
            } else {
                directory = anywhere(value)
            }
        }
        let title = keys["title"] ?? name
        let completion = keys["completion"].map { CompletionDeclaration.extensionSource($0, name: name, title: title) }
        return .success(
            ScriptCommand(
                id: id, source: source, file: file, name: name, alias: alias, title: title,
                description: keys["description"], group: keys["group"],
                keywords: keys["keywords"].map {
                    $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                } ?? [],
                icon: icon, input: input, arguments: arguments, output: output, background: background, status: status,
                confirm: confirm, timeout: timeout, queryDelay: queryDelay, directory: directory,
                extensionDirectory: extensionDirectory, launch: launch, completion: completion))
    }

    static func duration(_ text: String) -> TimeInterval? {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        let units: [Character: Double] = ["s": 1, "m": 60, "h": 3600, "d": 86400]
        if let unit = text.last, let factor = units[unit], let value = Double(text.dropLast()), value > 0 {
            return min(value * factor, .longestOutsideTime)
        }
        return Double(text).flatMap { $0 > 0 ? min($0, .longestOutsideTime) : nil }
    }

    static func argument(_ json: String) -> Argument? {
        guard let object = (try? OutsideJSON.object(with: Data(json.utf8))) as? [String: Any] else { return nil }
        guard let kind = Argument.Kind(rawValue: object["type"] as? String ?? "text") else { return nil }
        var argument = Argument(
            kind: (object["secure"] as? Bool) == true ? .password : kind,
            placeholder: object["placeholder"] as? String ?? "",
            optional: object["optional"] as? Bool ?? false,
            percentEncoded: object["percentEncoded"] as? Bool ?? false)
        if kind == .dropdown {
            let data = object["data"] as? [[String: Any]] ?? []
            argument.choices = data.compactMap { item in
                guard let value = item["value"].map({ "\($0)" }) else { return nil }
                return Argument.Choice(title: item["title"].map { "\($0)" } ?? value, value: value)
            }
            if argument.choices.isEmpty { return nil }
        }
        return argument
    }
}

extension ScriptCommand {
    public func arguments(from text: String) -> Result<[String], ArgumentProblem> {
        guard !arguments.isEmpty else { return .success([]) }
        let parts = Self.split(text, into: arguments.count)

        let missing = zip(arguments, parts).enumerated().filter { !$0.element.0.optional && $0.element.1.isEmpty }
            .map { $0.element.0.placeholder.isEmpty ? "$\($0.offset + 1)" : $0.element.0.placeholder }
        guard missing.isEmpty else { return .failure(.missing(missing)) }
        var values: [String] = []
        for (argument, part) in zip(arguments, parts) {
            var value = part
            if argument.kind == .dropdown, !part.isEmpty {
                let typed = part.lowercased()
                guard let choice = argument.choices.first(where: { $0.value.lowercased() == typed || $0.title.lowercased() == typed })
                else { return .failure(.notAChoice(argument.placeholder, argument.choices.map(\.title))) }
                value = choice.value
            }
            if argument.percentEncoded { value = value.addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? value }
            values.append(value)
        }
        return .success(values)
    }

    public static func split(_ text: String, into count: Int) -> [String] {
        guard count > 0 else { return [] }
        var parts: [String] = []
        var rest = Substring(text)
        while parts.count < count - 1, let comma = rest.firstIndex(where: { $0 == "," || $0 == "，" }) {
            parts.append(String(rest[..<comma]))
            rest = rest[rest.index(after: comma)...]
        }
        parts.append(String(rest))
        parts = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        while parts.count < count { parts.append("") }
        return parts
    }

    static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

public struct ScriptContext: Equatable, Sendable {
    public var language: String
    public var inputLanguage: String
    public var app: String?
    public var query: String

    public init(language: String, inputLanguage: String, app: String?, query: String) {
        self.language = language
        self.inputLanguage = inputLanguage
        self.app = app
        self.query = query
    }

    public func environment(
        for command: ScriptCommand, base: [String: String], preferences: [String: String] = [:],
        status: Bool = false, action: Bool = false
    ) -> [String: String] {
        var env = base
        env["ALLINONEIME_PROTOCOL"] = String(ScriptCommand.protocolVersion)
        env["ALLINONEIME_VERSION"] = AppVersion.string
        env["ALLINONEIME_LANGUAGE"] = language
        env["ALLINONEIME_INPUT_LANGUAGE"] = inputLanguage
        env["ALLINONEIME_APP"] = app ?? ""
        env["ALLINONEIME_QUERY"] = command.arguments.contains { $0.kind == .password } ? "" : query
        env["ALLINONEIME_EXTENSION_DIR"] = command.extensionDirectory.path
        if status { env["ALLINONEIME_STATUS"] = "1" }
        if action { env["ALLINONEIME_ACTION"] = "run" }
        for (name, value) in preferences { env[ExtensionBundle.Preference.variable(name)] = value }
        return env
    }
}
