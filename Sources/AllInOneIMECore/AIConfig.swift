import Foundation

public enum AIConfig {
    public static let maxOutputLanguages = 5
    public static let undoWindow: TimeInterval = 10 * 60

    public enum Setting: String, CaseIterable, Sendable {
        case outputLanguages, inputLanguages, defaultInput, candidateLayout
        case commandTrigger
        case typeOut, typeOutRate, typeOutVaries, typeOutMistakes
        case useSelection, rememberQuestions
        case redactionEnabled = "redaction.enabled", redactionEmails = "redaction.emails", redactionPhones = "redaction.phones"
        case redactionCards = "redaction.cards", redactionKeys = "redaction.keys", redactionIPs = "redaction.ips"
        case redactionWordsAdd = "redaction.customWords.add"
        case checkForUpdates
        case provider, awsProfile, region, modelId
        case anthropicModel = "anthropic.model", geminiModel = "gemini.model", openaiModel = "openai.model"
        case openaiBaseURL = "openai.baseURL"

        public var path: String { rawValue }

        public var isFlag: Bool { AIConfig.flagPath(self) != nil }

        public static func model(of provider: Provider) -> Setting? {
            switch provider {
            case .bedrock: return .modelId
            case .anthropic: return .anthropicModel
            case .gemini: return .geminiModel
            case .openai: return .openaiModel
            case .hosted, .apple: return nil
            }
        }

        var modelProvider: Provider? {
            switch self {
            case .modelId: return .bedrock
            case .anthropicModel: return .anthropic
            case .geminiModel: return .gemini
            case .openaiModel: return .openai
            default: return nil
            }
        }
    }

    public enum AppField: String, CaseIterable, Sendable {
        case noAI, suggestionsInsert
    }

    public enum RemovedAppField: String, CaseIterable, Sendable {
        case inputLanguage, rewriteStyles, typeOut

        static func of(_ path: String) -> (app: String, field: RemovedAppField)? {
            let path = path.trimmingCharacters(in: .whitespaces)
            guard path.hasPrefix("appProfiles.") else { return nil }
            let rest = path.dropFirst("appProfiles.".count)
            guard let dot = rest.lastIndex(of: "."), dot > rest.startIndex,
                let field = RemovedAppField(rawValue: String(rest[rest.index(after: dot)...]))
            else { return nil }
            let app = String(rest[..<dot])
            return app.trimmingCharacters(in: .whitespaces).isEmpty ? nil : (app, field)
        }
    }

    public enum Key: Hashable, Sendable {
        case setting(Setting)
        case app(String, AppField)
        case forbidden(String, secret: Bool)
        case iCloudSync
        case autocomplete

        public var path: String {
            switch self {
            case .iCloudSync: return "iCloudSync.enabled"
            case .autocomplete: return "autocomplete"
            case let .setting(setting): return setting.path
            case let .app(app, field): return "appProfiles.\(app).\(field.rawValue)"
            case let .forbidden(path, _): return path
            }
        }

        public static func parse(_ path: String) -> Key? {
            let path = path.trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty, !path.contains(where: \.isNewline) else { return nil }
            if looksSecret(path) { return .forbidden(path, secret: true) }
            if let setting = Setting(rawValue: path) { return .setting(setting) }
            if path == Key.iCloudSync.path { return .iCloudSync }
            if path == Key.autocomplete.path { return .autocomplete }
            if path.hasPrefix("appProfiles.") {
                let rest = path.dropFirst("appProfiles.".count)
                guard let dot = rest.lastIndex(of: "."), dot > rest.startIndex else { return .forbidden(path, secret: false) }
                let app = String(rest[..<dot]), name = String(rest[rest.index(after: dot)...])
                guard let field = AppField(rawValue: name), AppProfile.isBundleID(app) || !app.trimmingCharacters(in: .whitespaces).isEmpty
                else { return .forbidden(path, secret: false) }
                return .app(app, field)
            }
            let root = String(path.prefix { $0 != "." })
            return knownRoots.contains(root) ? .forbidden(path, secret: false) : nil
        }

        static func looksSecret(_ path: String) -> Bool {
            path.lowercased().split(separator: ".").contains { part in
                part == "key"
                    || [
                        "apikey", "api_key", "apikeys", "secret", "token", "password", "credential", "credentials", "keychain",
                        "access_key", "accesskey", "access_key_id", "secret_access_key",
                    ].contains { part == $0 || part.hasSuffix("_" + $0) }
                    || part.hasSuffix("apikey") || part.hasSuffix("secret") || part.hasSuffix("password") || part.hasSuffix("token")
            }
        }

        static let knownRoots: Set<String> = Set(Config.allKeys + Config.retiredKeys).union([
            "extensionSources", "plugins", "extensions", "hosted", "apple", "bedrock", "jargon",
        ])
    }

    public static let regions = [
        "us-east-1", "us-east-2", "us-west-1", "us-west-2", "ca-central-1", "sa-east-1", "eu-central-1", "eu-central-2",
        "eu-west-1", "eu-west-2", "eu-west-3", "eu-north-1", "eu-south-1", "eu-south-2", "ap-northeast-1", "ap-northeast-2",
        "ap-northeast-3", "ap-south-1", "ap-south-2", "ap-southeast-1", "ap-southeast-2", "ap-southeast-3", "ap-southeast-4",
        "ap-east-2", "me-central-1", "il-central-1", "us-gov-west-1", "us-gov-east-1",
    ]

    public indirect enum JSONValue: Hashable, Sendable {
        case null
        case bool(Bool)
        case number(Double)
        case string(String)
        case array([JSONValue])
        case object([String: JSONValue])

        var foundation: Any {
            switch self {
            case .null: return NSNull()
            case let .bool(value): return value
            case let .number(value): return value
            case let .string(value): return value
            case let .array(items): return items.map(\.foundation)
            case let .object(fields): return fields.mapValues(\.foundation)
            }
        }

        public var json: String {
            guard
                let data = try? JSONSerialization.data(
                    withJSONObject: foundation,
                    options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes])
            else { return "null" }
            return String(decoding: data, as: UTF8.self)
        }

        var strings: [String]? {
            guard case let .array(items) = self else { return nil }
            var out: [String] = []
            for item in items {
                guard case let .string(text) = item else { return nil }
                out.append(text)
            }
            return out
        }
    }

    public struct Change: Equatable, Sendable {
        public var key: Key
        public var value: JSONValue

        public init(key: Key, value: JSONValue) {
            self.key = key
            self.value = value
        }
    }

    public struct Proposal: Equatable, Sendable {
        public var changes: [Change]
        public var note: String?

        public init(changes: [Change], note: String? = nil) {
            self.changes = changes
            self.note = note
        }
    }

    public enum ParseError: Error, Equatable, Sendable {
        case unreadable
        case unknownKey(String)
    }

    public static func parse(_ text: String) throws -> Proposal {
        let body = unfenced(text)
        guard let data = body.data(using: .utf8),
            let object = (try? OutsideJSON.object(with: data)) as? [String: Any],
            Set(object.keys).isSubset(of: ["changes", "note"]),
            let list = object["changes"] as? [Any]
        else { throw ParseError.unreadable }
        var note: String?
        switch object["note"] {
        case nil, is NSNull: note = nil
        case let text as String: note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        default: throw ParseError.unreadable
        }
        var changes: [Change] = []
        for item in list {
            guard let fields = item as? [String: Any], Set(fields.keys) == ["key", "value"],
                let path = fields["key"] as? String, let raw = fields["value"], let value = JSONValue(raw)
            else { throw ParseError.unreadable }
            guard let key = Key.parse(path) else { throw ParseError.unknownKey(path) }
            changes.removeAll { $0.key.path.caseInsensitiveCompare(key.path) == .orderedSame }
            changes.append(Change(key: key, value: value))
        }
        return Proposal(changes: changes, note: note?.isEmpty == true ? nil : note)
    }

    static func unfenced(_ text: String) -> String {
        onlyObject(in: text) ?? withoutFence(text)
    }

    static func withoutFence(_ text: String) -> String {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("```"), body.hasSuffix("```"), body.count >= 6 {
            body = String(body.dropFirst(3).dropLast(3))
            if let newline = body.firstIndex(of: "\n"), body[..<newline].allSatisfy({ $0.isLetter }) {
                body = String(body[body.index(after: newline)...])
            }
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return body
    }

    public enum Edit: Equatable, Sendable {
        case outputLanguages([OutputLanguage])
        case inputLanguages([Language])
        case defaultInput(Language)
        case rewriteStyles([String])
        case candidateLayout(CandidateArrangement)
        case commandTrigger(String, chord: KeyShortcut? = nil)
        case flag(Setting, Bool)
        case typeOutRate(Double)
        case addWords([String])
        case customWords([String])
        case app(String, AppValue)
        case provider(Provider)
        case awsProfile(String)
        case region(String?)
        case model(Provider, String?)
        case baseURL(String?)
        case iCloudSync(Bool)
        case autocomplete(Bool)
    }

    public enum Action: Equatable, Sendable {
        case resaveConfig
        case enableInputMethod
        case openPrivacy(Doctor.PrivacyPane)
        case downloadPack(Language)
        case openAppleIntelligenceSettings
        case checkForUpdates
        case copyCommand(String)
    }

    public enum AppValue: Equatable, Sendable {
        case noAI(Bool?)
        case suggestionsInsert(SuggestionsInsert?)
    }

    @discardableResult
    public static func apply(_ edits: [Edit], to config: inout Config) -> [Edit] {
        applyRecording(edits, to: &config).map(\.undo)
    }

    static func applyRecording(_ edits: [Edit], to config: inout Config) -> [(undo: Edit, written: Edit)] {
        var out: [(undo: Edit, written: Edit)] = []
        for edit in edits {
            let before = inverse(of: edit, in: config)
            applyOne(edit, to: &config)
            agree(to: edit, in: &config)
            out.append((before, inverse(of: edit, in: config)))
        }
        return out.reversed()
    }

    private static func applyOne(_ edit: Edit, to config: inout Config) {
        switch edit {
        case let .outputLanguages(languages): config.setOrder(languages)
        case let .inputLanguages(languages): config.setOrder(languages)
        case let .defaultInput(language):
            config.setOrder([language] + config.inputLanguages.filter { $0 != language })
        case let .rewriteStyles(names): config.rewriteStyles = names
        case let .candidateLayout(layout): config.candidateLayout = layout
        case let .commandTrigger(symbol, chord): (config.commandTrigger, config.magicChord) = (symbol, chord)
        case let .flag(setting, on): setFlag(setting, on, in: &config)
        case let .typeOutRate(rate): config.typeOutRate = rate
        case let .addWords(words):
            let have = Set(config.redaction.customWords.map { $0.lowercased() })
            config.redaction.customWords += words.filter { !have.contains($0.lowercased()) }
        case let .customWords(words): config.redaction.customWords = words
        case let .app(app, value):
            config.changeProfile(for: app, dropsEmpty: true) { profile in
                switch value {
                case let .noAI(on): profile.noAI = on == true ? true : nil
                case let .suggestionsInsert(insert): profile.suggestionsInsert = insert
                }
            }
        case let .provider(provider): config.provider = provider
        case let .awsProfile(profile): config.awsProfile = profile
        case let .region(region): config.region = region
        case let .model(provider, model): setModel(model, of: provider, in: &config)
        case let .baseURL(url): config.openai.baseURL = url
        case let .iCloudSync(on): config.iCloudSync.enabled = on
        case let .autocomplete(on): (config.autocomplete, config.cloudAutocompleteMac) = (on, nil)
        }
    }

    static func inverse(of edit: Edit, in config: Config) -> Edit {
        switch edit {
        case .outputLanguages: return .outputLanguages(config.outputLanguages)
        case .inputLanguages, .defaultInput: return .inputLanguages(config.inputLanguages)
        case .rewriteStyles: return .rewriteStyles(config.rewriteStyles)
        case .candidateLayout: return .candidateLayout(config.candidateLayout)
        case .commandTrigger: return .commandTrigger(config.commandTrigger, chord: config.magicChord)
        case let .flag(setting, _): return .flag(setting, flag(setting, in: config))
        case .typeOutRate: return .typeOutRate(config.typeOutRate)
        case .addWords, .customWords: return .customWords(config.redaction.customWords)
        case let .app(app, value):
            let profile = config.profile(for: app)
            switch value {
            case .noAI: return .app(app, .noAI(profile?.noAI))
            case .suggestionsInsert: return .app(app, .suggestionsInsert(profile?.suggestionsInsert))
            }
        case .provider: return .provider(config.provider)
        case .awsProfile: return .awsProfile(config.awsProfile)
        case .region: return .region(config.region)
        case let .model(provider, _): return .model(provider, storedModel(of: provider, in: config))
        case .baseURL: return .baseURL(config.openai.baseURL)
        case .iCloudSync: return .iCloudSync(config.iCloudSync.enabled)
        case let .autocomplete(on): return .autocomplete(on ? config.autocompleteAgreed : config.autocomplete)
        }
    }

    public struct Applied: Equatable, Sendable {
        public var undo: [Edit]
        public var date: Date
        public var count: Int
        public var written: [Edit]

        public init(undo: [Edit], date: Date, count: Int, written: [Edit] = []) {
            self.undo = undo
            self.date = date
            self.count = count
            self.written = written
        }

        public func canUndo(at now: Date) -> Bool {
            now.timeIntervalSince(date) <= AIConfig.undoWindow && now >= date.addingTimeInterval(-1)
        }
    }

    public static func applying(_ edits: [Edit], at url: URL = Config.defaultURL, now: Date = Platform.current.clock.now) throws -> Applied
    {
        fileLock.lock(); defer { fileLock.unlock() }
        let before = try Config.load(from: url)
        var config = before
        let recorded = applyRecording(edits, to: &config)
        try writing(config, from: before, keys: changedKeys(before, config), at: url)
        return Applied(undo: recorded.map(\.undo), date: now, count: edits.count, written: recorded.map(\.written))
    }

    public struct UndoReport: Equatable, Sendable {
        public var undone: Int
        public var skipped: [Edit]
    }

    public static func undoing(_ applied: Applied, at url: URL = Config.defaultURL, now: Date = Platform.current.clock.now) throws
        -> UndoReport?
    {
        guard applied.canUndo(at: now) else { return nil }
        fileLock.lock(); defer { fileLock.unlock() }
        let before = try Config.load(from: url)
        var config = before
        var report = UndoReport(undone: 0, skipped: [])
        for (index, edit) in applied.undo.enumerated() {
            if applied.written.indices.contains(index), inverse(of: edit, in: config) != applied.written[index] {
                report.skipped.append(edit)
                continue
            }
            applyOne(edit, to: &config)
            report.undone += 1
        }
        try writing(config, from: before, keys: changedKeys(before, config), at: url)
        return report
    }

    public static func undo(_ applied: Applied, at url: URL = Config.defaultURL, now: Date = Platform.current.clock.now) throws -> Bool {
        try undoing(applied, at: url, now: now) != nil
    }

    static let companions: [String: [String]] = [
        "outputLanguages": ["outputLanguage"], "outputLanguage": ["outputLanguages"],
        "inputLanguages": ["defaultInput"], "defaultInput": ["inputLanguages"],
    ]

    public static func changedKeys(_ old: Config, _ new: Config) -> Set<String> {
        let a = encoded(old), b = encoded(new)
        return Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }
    }

    public static let fileLock = NSRecursiveLock()

    static func encoded(_ config: Config) -> [String: JSONValue] {
        guard let data = try? JSONEncoder().encode(config),
            case let .object(object)? = (try? OutsideJSON.object(with: data))
                .flatMap(JSONValue.init)
        else { return [:] }
        return object
    }

    static func flagPath(_ setting: Setting) -> WritableKeyPath<Config, Bool>? {
        switch setting {
        case .typeOut: return \.typeOut
        case .typeOutVaries: return \.typeOutVaries
        case .typeOutMistakes: return \.typeOutMistakes
        case .useSelection: return \.useSelection
        case .rememberQuestions: return \.rememberQuestions
        case .redactionEnabled: return \.redaction.enabled
        case .redactionEmails: return \.redaction.emails
        case .redactionPhones: return \.redaction.phones
        case .redactionCards: return \.redaction.cards
        case .redactionKeys: return \.redaction.keys
        case .redactionIPs: return \.redaction.ips
        case .checkForUpdates: return \.checkForUpdates
        default: return nil
        }
    }

    static func flag(_ setting: Setting, in config: Config) -> Bool {
        flagPath(setting).map { config[keyPath: $0] } ?? false
    }

    static func setFlag(_ setting: Setting, _ on: Bool, in config: inout Config) {
        if let path = flagPath(setting) { config[keyPath: path] = on }
    }

    static func storedModel(of provider: Provider, in config: Config) -> String? {
        switch provider {
        case .bedrock: return config.modelId
        case .anthropic: return config.anthropic.model
        case .gemini: return config.gemini.model
        case .openai: return config.openai.model
        case .hosted, .apple: return nil
        }
    }

    static func setModel(_ model: String?, of provider: Provider, in config: inout Config) {
        switch provider {
        case .bedrock: if let model { config.modelId = model }
        case .anthropic: config.anthropic.model = model
        case .gemini: config.gemini.model = model
        case .openai: config.openai.model = model
        case .hosted, .apple: break
        }
    }
}
