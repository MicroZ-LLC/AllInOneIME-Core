import Crypto
import Foundation

public enum ICloudSync {
    public enum Category: String, CaseIterable, Codable, Sendable {
        case settings
        case jargon
        case learnedWords
        case hiddenWords
        case recentQuestions
    }

    public static let settingsKeys: [String] = [
        "provider", "awsProfile", "region", "modelId", "anthropic", "gemini", "openai",
        "maxTokens", "temperature", "timeoutSeconds",
        "outputLanguages", "inputLanguages", "codingLanguage", "presetCommands", "addonCommands", "improveTranslates", "voiceInputOn",
        "voiceLimitMinutes", "actionKey", "commandTrigger", "uiLanguage",
        "claudeInBackground", "rememberQuestions", "questionContinueIn", "menuBarIcon",
        "typeOut", "typeOutRate", "typeOutVaries", "typeOutMistakes", "fuzzyPinyin", "chineseCharacters", "pinyinScheme", "shapeCode",
        "keyboardLayouts", "candidateLayout", "keyHints",
        "switchKey", "checkForUpdates", "notifiesUpdates", "installsUpdates", "useSelection", "redaction", "learnsEnglishWords",
        "textReplacements", "translateAsYouType", "suggestionsInsert",
    ]
    public static let appPrefix = "appProfiles."
    public static let commandsKey = "customCommands"
    public static let hiddenWordsKey = "redaction.customWords"
    public static let englishWordsKey = "englishWords"
    public static let addedEnglishWordsKey = "addedEnglishWords"
    public static let removedCandidatesKey = "removedCandidates"
    public static let jargonKey = "file:jargon"
    public static let questionsKey = "file:questions"

    public static let neverSynced: Set<String> = [
        "extensionSources", "extensionFolders", "hiddenExtensionFolders", "findRaycastScripts", "disabledExtensions",
        "hiddenFromCommandList", "extensionPreferences", "jargonFile", "iCloudSync", "typeOutSpeed", "outputLanguage",
        "defaultInput", "typeOutNoTyposApps", "recentApps", "notes", "agent", "agentCommand", "agentPageContext", "yourName",
        "autocomplete", "cloudAutocompleteMac",
        "suggestions", "completionSources", "completionSourcesOff", "pluginsSeen", "pluginPreferences", "unconfirmedCommands",
        "clipboardHistory", "clipboardHistoryLimit", "sendsInstallID", "questionBackend", "sessionMCP", "questionRounds", "rewriteStyles",
        "magicChord", "betaUpdates", "calendarHolidays", "holidayCalendars",
    ]

    public static func category(of key: String) -> Category? {
        if neverSynced.contains(key) { return nil }
        if settingsKeys.contains(key) { return .settings }
        if key.hasPrefix(appPrefix), AppProfile.isBundleID(String(key.dropFirst(appPrefix.count))) { return .settings }
        switch key {
        case commandsKey, jargonKey: return .jargon
        case hiddenWordsKey: return .hiddenWords
        case englishWordsKey, addedEnglishWordsKey, removedCandidatesKey: return .learnedWords
        case questionsKey: return .recentQuestions
        default: return nil
        }
    }

    public static let folderName = "AllInOneIME"
    public static let settingsFile = "settings.json"
    public static let jargonFile = "jargon.txt"
    public static let questionsFile = "questions.json"
    public static let rimeFolder = "rime"

    public struct Stamp: Equatable, Comparable, Sendable {
        public var modified: Date
        public var by: String

        public init(modified: Date, by: String) {
            self.modified = modified
            self.by = by
        }

        public static func < (a: Stamp, b: Stamp) -> Bool {
            a.modified != b.modified ? a.modified < b.modified : a.by < b.by
        }

        public static func joining(_ mac: String) -> Stamp { Stamp(modified: Date(timeIntervalSince1970: 0), by: mac) }

        public var isJoining: Bool { modified.timeIntervalSince1970 == 0 }
    }

    public static func dateText(_ date: Date) -> String {
        dateFormatters.withLock { $0.milliseconds.string(from: date) }
    }

    public static func date(_ text: String) -> Date? {
        dateFormatters.withLock { $0.milliseconds.date(from: text) ?? $0.seconds.date(from: text) }
    }

    private static let dateFormatters = Locked(
        initialState: (
            milliseconds: isoFormatter([.withInternetDateTime, .withFractionalSeconds]),
            seconds: isoFormatter([.withInternetDateTime])
        ))

    private static func isoFormatter(_ options: ISO8601DateFormatter.Options) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        return formatter
    }

    public struct RemoteSettings: Equatable, Sendable {
        public var entries: [String: Entry]
        var text: String?

        public init(entries: [String: Entry] = [:]) {
            self.entries = entries
            text = nil
        }

        public enum ReadError: Error, Equatable { case notAnObject }

        public static func parse(_ data: Data) throws -> RemoteSettings {
            guard case let .object(fields)? = AIConfig.JSONValue.read(data, limit: OutsideJSON.maximumDepth + 1) else {
                throw ReadError.notAnObject
            }
            var settings = RemoteSettings(entries: fields.compactMapValues(Entry.init(json:)))
            settings.text = String(decoding: data, as: UTF8.self)
            return settings
        }

        public func removing(_ keys: Set<String>) -> Data {
            if let text, let out = JSONFileText.patched(text, setting: [:], keys: keys) { return Data(out.utf8) }
            return whole { all in for key in keys { all[key] = nil } }
        }

        public func patched(with changes: [String: Entry]) -> Data {
            let values = changes.mapValues(\.json)
            if let text, let out = JSONFileText.patched(text, setting: values, keys: Set(values.keys)) { return Data(out.utf8) }
            return whole { all in for (key, value) in values { all[key] = value } }
        }

        private func whole(_ edit: (inout [String: AIConfig.JSONValue]) -> Void) -> Data {
            var all = entries.mapValues(\.json)
            edit(&all)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return (try? encoder.encode(AIConfig.JSONValue.object(all))) ?? Data("{}".utf8)
        }
    }

    public struct State: Equatable, Sendable {
        public var macID: String
        public var machine: String?
        public var entries: [String: Entry] = [:]
        public var lastSync: Date?
        public var lastError: String?
        public var rejected: [String: Rejection] = [:]
        public var setAside: String?
        public var joined: Set<Category> = []
        public var paused: Set<Category> = []
        public var ownConfigWrite: Date?
        public var questionsSeen: [String: Date] = [:]
        public var questionsCleared: Date?
        public var pendingRemovals: Set<Category> = []

        public init(macID: String = UUID().uuidString) { self.macID = macID }

        public var hasSynced: Bool { !joined.isEmpty }

        public struct Rejection: Equatable, Sendable {
            public var stamp: Stamp
            public var problem: Problem
        }

        public static func load(from url: URL) -> State {
            guard let data = try? Data(contentsOf: url),
                case let .object(fields)? = AIConfig.JSONValue.read(data, limit: OutsideJSON.maximumDepth + 2),
                case let .string(mac)? = fields["macID"], !mac.isEmpty
            else { return State() }
            var state = State(macID: mac)
            if case let .object(entries)? = fields["entries"] {
                state.entries = entries.filter { !$0.key.contains("#") }.compactMapValues(Entry.init(json:))
            }
            if case let .string(text)? = fields["lastSync"] { state.lastSync = ICloudSync.date(text) }
            if case let .string(text)? = fields["lastError"] { state.lastError = text }
            if case let .string(text)? = fields["setAside"] { state.setAside = text }
            if case let .string(text)? = fields["machine"] { state.machine = text }
            if let names = fields["joined"]?.strings { state.joined = Set(names.compactMap(Category.init(rawValue:))) }
            if let names = fields["paused"]?.strings { state.paused = Set(names.compactMap(Category.init(rawValue:))) }
            if case let .string(text)? = fields["ownConfigWrite"] { state.ownConfigWrite = ICloudSync.date(text) }
            if case let .object(seen)? = fields["questionsSeen"] {
                state.questionsSeen = seen.compactMapValues {
                    if case let .string(text) = $0 { return ICloudSync.date(text) } else { return nil }
                }
            }
            if case let .string(text)? = fields["questionsCleared"] { state.questionsCleared = ICloudSync.date(text) }
            if let names = fields["pendingRemovals"]?.strings { state.pendingRemovals = Set(names.compactMap(Category.init(rawValue:))) }
            if case let .object(rejected)? = fields["rejected"] {
                for (key, value) in rejected {
                    guard case let .object(f) = value, case let .string(modified)? = f["modified"], let date = ICloudSync.date(modified),
                        case let .string(by)? = f["by"], case let .string(raw)? = f["problem"], let problem = Problem(rawValue: raw)
                    else { continue }
                    state.rejected[key] = Rejection(stamp: Stamp(modified: date, by: by), problem: problem)
                }
            }
            return state
        }

        public func write(to url: URL) throws {
            var fields: [String: AIConfig.JSONValue] = ["macID": .string(macID), "entries": .object(entries.mapValues(\.json))]
            if let lastSync { fields["lastSync"] = .string(ICloudSync.dateText(lastSync)) }
            if let lastError { fields["lastError"] = .string(lastError) }
            if let setAside { fields["setAside"] = .string(setAside) }
            if let machine { fields["machine"] = .string(machine) }
            if !joined.isEmpty { fields["joined"] = .array(joined.map(\.rawValue).sorted().map { .string($0) }) }
            if !paused.isEmpty { fields["paused"] = .array(paused.map(\.rawValue).sorted().map { .string($0) }) }
            if let ownConfigWrite { fields["ownConfigWrite"] = .string(ICloudSync.dateText(ownConfigWrite)) }
            if !questionsSeen.isEmpty { fields["questionsSeen"] = .object(questionsSeen.mapValues { .string(ICloudSync.dateText($0)) }) }
            if let questionsCleared { fields["questionsCleared"] = .string(ICloudSync.dateText(questionsCleared)) }
            if !pendingRemovals.isEmpty { fields["pendingRemovals"] = .array(pendingRemovals.map(\.rawValue).sorted().map { .string($0) }) }
            if !rejected.isEmpty {
                fields["rejected"] = .object(
                    rejected.mapValues { rejection in
                        .object([
                            "modified": .string(ICloudSync.dateText(rejection.stamp.modified)), "by": .string(rejection.stamp.by),
                            "problem": .string(rejection.problem.rawValue),
                        ])
                    })
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try SystemFileOps.createPrivateFolder(at: url.deletingLastPathComponent())
            try Platform.current.files.writePrivate(encoder.encode(AIConfig.JSONValue.object(fields)), to: url)
        }

        public static var defaultURL: URL {
            CorePaths.dataDir.appendingPathComponent("iCloudSync/state.json")
        }
    }

    public static func values(of config: Config, in categories: Set<Category>) -> [String: AIConfig.JSONValue] {
        let encoded = AIConfig.encoded(config)
        var out: [String: AIConfig.JSONValue] = [:]
        if categories.contains(.settings) {
            for key in settingsKeys { out[key] = encoded[key] }
            (out["learnsEnglishWords"], out["translateAsYouType"]) = (.bool(config.learnsEnglishWords), .bool(config.translateAsYouType))
            out["switchKey"] = .string(config.switchKey.rawValue)
            (out["notifiesUpdates"], out["installsUpdates"]) = (.bool(config.notifiesUpdates), .bool(config.installsUpdates))
            out["commandTrigger"] = .string(config.commandTrigger)
            if case var .object(redaction)? = encoded["redaction"] {
                redaction["customWords"] = nil
                out["redaction"] = .object(redaction)
            }
            if case let .object(apps)? = encoded["appProfiles"] {
                for (app, profile) in apps {
                    if let synced = syncedPart(of: profile) { out[appPrefix + app] = synced }
                }
            }
        }
        if categories.contains(.jargon) { out[commandsKey] = encoded[commandsKey] }
        if categories.contains(.hiddenWords), case let .object(redaction)? = encoded["redaction"] {
            out[hiddenWordsKey] = redaction["customWords"] ?? .array([])
        }
        if categories.contains(.learnedWords) {
            for key in [englishWordsKey, addedEnglishWordsKey, removedCandidatesKey] { out[key] = encoded[key] ?? .array([]) }
        }
        return out
    }

    public static func fileValue(_ data: Data) -> AIConfig.JSONValue {
        .object(["sha256": .string(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())])
    }

    public enum Mode: Equatable, Sendable {
        case joining
        case rejoining
        case normal
    }

    public static let mergedOnJoin: Set<String> = [
        commandsKey, hiddenWordsKey, englishWordsKey, addedEnglishWordsKey,
        removedCandidatesKey, jargonKey,
    ]

    public struct Plan: Equatable, Sendable {
        public var incoming: [String: Entry] = [:]
        public var outgoing: [String: Entry] = [:]
        public var entries: [String: Entry] = [:]
        public var kept: [String: Entry] = [:]
        public var merges: [String: Entry] = [:]
        public var provisional: Set<String> = []
        public var listMerged: [String: Entry] = [:]
        public var replaced: [String] = []
    }

    public static func plan(
        local: [String: AIConfig.JSONValue], known: [String: Entry], remote: [String: Entry]?,
        categories: Set<Category>, modes: [Category: Mode] = [:], mac: String, now: Date,
        changedAt: (String) -> Date? = { _ in nil }, ignoringLocalAbsence: Set<String> = [],
        refused: [String: Stamp] = [:]
    ) -> Plan {
        var plan = Plan()
        var all = Set(local.keys).union(known.keys)
        if let remote { all.formUnion(remote.keys) }
        let defaults = values(of: .default, in: categories)
        for key in all.sorted() {
            guard let category = category(of: key), categories.contains(category) else {
                if let record = known[key] { plan.entries[key] = record }
                continue
            }
            let value = local[key]
            let record = known[key]
            let theirs = remote?[key]
            let absent = value == nil && ignoringLocalAbsence.contains(key)
            func take(_ theirs: Entry, keeping: Entry?) {
                plan.take(key, theirs, keeping: keeping, over: value, absent: absent)
            }
            func real(_ entry: Entry) -> Entry {
                realEntry(entry, unset: defaults[key], mac: mac, now: now)
            }
            func merge(_ theirs: Entry, keeping: Entry?, provisional: Bool) {
                plan.merges[key] = theirs
                if provisional { plan.provisional.insert(key) }
                plan.kept[key] = keeping
            }
            let keyMode = mode(of: key, modes[category] ?? .normal, record: record, value: value, theirs: theirs, defaults: defaults)
            if itemTimedKeys.contains(key), record != nil || mergedOnJoin.contains(key) || keyMode == .normal {
                planList(
                    ListInput(
                        key: key, value: value, record: record, theirs: theirs, online: remote != nil, mode: keyMode,
                        unset: defaults[key], added: addedWords(local, remote, known), refused: refused[key], mac: mac, now: now,
                        changedAt: changedAt(key)), into: &plan)
                continue
            }
            switch keyMode {
            case .joining:
                guard remote != nil else { continue }
                if let theirs {
                    if let value, theirs.value != nil, value != theirs.value, mergedOnJoin.contains(key) {
                        merge(theirs, keeping: Entry(value: value, stamp: .joining(mac)), provisional: true)
                        continue
                    }
                    take(theirs, keeping: value.map { Entry(value: $0, stamp: .joining(mac)) })
                } else if let value {
                    let entry = Entry(value: value, stamp: .joining(mac))
                    plan.outgoing[key] = entry
                    plan.entries[key] = mergedOnJoin.contains(key) ? Entry(value: value, stamp: entry.stamp, base: entry.stamp) : entry
                }
            case .rejoining:
                guard remote != nil else {
                    if let record { plan.entries[key] = record }
                    continue
                }
                let changedHere = absent ? false : record.map { $0.value != value } ?? (value != nil)
                let filler = theirs.map { $0.stamp.isJoining && $0.stamp.by != mac && record != nil && $0.stamp != record?.stamp } ?? false
                let changedThere = (theirs.map { $0.stamp != record?.stamp } ?? false) && !filler
                let held = value.map { Entry(value: $0, stamp: record?.stamp ?? .joining(mac)) }
                if changedHere, let value, let theirs, theirs.value != nil, value != theirs.value, mergedOnJoin.contains(key) {
                    merge(theirs, keeping: held, provisional: false)
                } else if let theirs, changedThere {
                    take(theirs, keeping: held ?? record)
                } else if changedHere {
                    plan.put(key, change(key, value, stamp: Stamp(modified: now, by: mac), on: record))
                } else if let record {
                    let entry = theirs == nil || filler ? real(record) : record
                    if let theirs, filler, entry.stamp.isJoining {
                        take(theirs, keeping: held ?? record)
                        continue
                    }
                    if entry != theirs, theirs == nil || filler { plan.outgoing[key] = entry }
                    plan.entries[key] = entry
                }
            case .normal:
                let mine = localEntry(key, value, record: record, absent: absent, mac: mac, now: now, changedAt: changedAt(key))
                guard remote != nil else {
                    plan.entries[key] = mine
                    continue
                }
                guard let theirs else {
                    if let mine { plan.put(key, real(mine)) }
                    continue
                }
                if key != jargonKey, let mine, mine == record, refused[key] == theirs.stamp {
                    plan.entries[key] = mine
                    plan.incoming[key] = theirs
                    plan.kept[key] = mine
                    continue
                }
                if mergedOnJoin.contains(key), let record, record.stamp.isJoining, record.stamp.by == mac, theirs.stamp.by != mac,
                    theirs.stamp != record.stamp, let value, theirs.value != nil, value != theirs.value,
                    theirs.base == nil || theirs.base != record.base
                {
                    merge(theirs, keeping: mine, provisional: true)
                    continue
                }
                if let mine, let record, theirs.stamp.isJoining, theirs.stamp != record.stamp {
                    let entry = real(mine)
                    if entry.stamp.isJoining {
                        take(theirs, keeping: mine)
                        continue
                    }
                    if entry != theirs { plan.outgoing[key] = entry }
                    plan.entries[key] = entry
                    continue
                }
                if let mine, mine.stamp >= theirs.stamp {
                    if mine.stamp > theirs.stamp { plan.outgoing[key] = mine }
                    plan.entries[key] = mine
                    continue
                }
                take(theirs, keeping: mine)
            }
        }
        for (key, entry) in plan.outgoing {
            if let carried = carryingUnknownFields(of: remote?[key]?.value, into: entry.value, key: key) {
                plan.outgoing[key] = entry.with(value: carried)
            }
        }
        return plan
    }

    static func changeBase(_ key: String, _ record: Entry?) -> Stamp? {
        guard mergedOnJoin.contains(key), let record else { return nil }
        return record.base ?? record.stamp
    }

    public enum Problem: String, Codable, Sendable {
        case wrongType
        case outOfRange
        case unknownValue
        case invalidCommand
        case noKey
        case noProfile
        case cannotDelete

        public func text(language: String) -> String {
            let t = InterfaceWords(language: language)
            switch self {
            case .wrongType: return t.tr("值的类型不对", "not the right kind of value")
            case .outOfRange: return t.tr("超出设置允许的范围", "out of the range Settings allows")
            case .unknownValue: return t.tr("这个版本不认识这个值", "a value this version doesn't know")
            case .invalidCommand: return t.tr("有设置里存不了的命令", "a command Settings couldn't save")
            case .noKey: return t.tr("这台 Mac 上没有它的密钥", "no key for it on this Mac")
            case .noProfile: return t.tr("这台 Mac 上没有这个 AWS profile", "no such AWS profile on this Mac")
            case .cannotDelete: return t.tr("这一项不能删除", "this setting can't be removed")
            }
        }

        public func text(chinese: Bool) -> String { text(language: InterfaceLanguage.code(chinese: chinese)) }
    }

    public static func problem(
        _ key: String, _ value: AIConfig.JSONValue?, environment env: Environment,
        in config: Config = .default
    ) -> Problem? {
        guard let value else {
            return key.hasPrefix(appPrefix)
                || [
                    "voiceLimitMinutes", "questionContinueIn", "codingLanguage", "suggestionsInsert", "chineseCharacters", "pinyinScheme",
                    "shapeCode", presetsKey,
                ].contains(key)
                ? nil : .cannotDelete
        }
        func number(_ range: ClosedRange<Double>) -> Problem? {
            guard case let .number(n) = value else { return .wrongType }
            return range.contains(n) ? nil : .outOfRange
        }
        func strings() -> [String]? { value.strings }
        if key.hasPrefix(appPrefix) { return appProblem(key, value) }
        switch key {
        case "improveTranslates", "voiceInputOn", "claudeInBackground", "rememberQuestions", "menuBarIcon", "typeOut",
            "typeOutVaries", "typeOutMistakes", "checkForUpdates", "notifiesUpdates", "installsUpdates", "useSelection",
            "learnsEnglishWords", "keyHints", "textReplacements", "translateAsYouType":
            if case .bool = value { return nil }
            return .wrongType
        case "provider":
            guard case let .string(name) = value else { return .wrongType }
            guard let provider = Provider(rawValue: name), env.offeredProviders.contains(provider) else { return .unknownValue }
            return [.anthropic, .gemini, .openai, .hosted].contains(provider)
                && env.keySent(by: provider, in: config) == .none ? .noKey : nil
        case "awsProfile":
            guard case let .string(name) = value else { return .wrongType }
            if name.trimmingCharacters(in: .whitespaces).isEmpty { return .outOfRange }
            return env.awsProfiles.map { $0().contains(name) } == false ? .noProfile : nil
        case "region":
            if value == .null { return nil }
            guard case let .string(region) = value else { return .wrongType }
            return AIConfig.regions.contains(region) ? nil : .unknownValue
        case "modelId":
            guard case let .string(model) = value else { return .wrongType }
            return model.trimmingCharacters(in: .whitespaces).isEmpty ? .outOfRange : nil
        case "anthropic", "gemini", "openai":
            guard case let .object(fields) = value, decodes(ProviderSettings.self, value) != nil else { return .wrongType }
            if case let .string(url)? = fields["baseURL"] {
                guard let parsed = URL(string: url), ["https", "http"].contains(parsed.scheme?.lowercased() ?? ""), parsed.host != nil
                else { return .outOfRange }
            }
            if case let .string(effort)? = fields["effort"], !["", "low", "medium", "high"].contains(effort) { return .unknownValue }
            if case let .number(t)? = fields["temperature"], !(0...2).contains(t) { return .outOfRange }
            return nil
        case "maxTokens": return number(200...4000)
        case "temperature": return value == .null ? nil : number(0...1)
        case "timeoutSeconds": return number(5...60)
        case "typeOutRate": return number(TypeOut.slowestRate...TypeOut.fastestRate)
        case "voiceLimitMinutes":
            guard case let .number(n) = value, n == n.rounded() else { return .wrongType }
            return Config.voiceLimitMinutesRange.contains(Config.whole(n)) ? nil : .outOfRange
        case "outputLanguages":
            guard let codes = strings() else { return .wrongType }
            let pattern = #"^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$"#
            guard codes.allSatisfy({ $0.range(of: pattern, options: .regularExpression) != nil }) else { return .unknownValue }
            return (1...AIConfig.maxOutputLanguages).contains(Set(codes).count) ? nil : .outOfRange
        case "inputLanguages":
            guard let codes = strings() else { return .wrongType }
            let known = codes.compactMap(Language.init(rawValue:))
            return known.isEmpty || Set(codes).count > Config.maxInputLanguages ? .outOfRange : nil
        case "codingLanguage":
            guard case let .string(language) = value else { return .wrongType }
            return CodingLanguagePack.isLanguage(language) ? nil : .unknownValue
        case "fuzzyPinyin", "addonCommands":
            return strings() == nil ? .wrongType : nil
        case presetsKey: return Config.isPresetCommands(value) ? nil : .wrongType
        case "questionContinueIn":
            guard let names = strings() else { return .wrongType }
            return names.contains(where: { ChatHandoff.Destination(rawValue: $0) != nil }) || names.isEmpty ? nil : .unknownValue
        case "keyboardLayouts":
            guard case let .object(fields) = value else { return .wrongType }
            return fields.values.allSatisfy { if case .string = $0 { return true } else { return false } } ? nil : .wrongType
        case "actionKey":
            return decodes(ActionKey.self, value) == nil ? .wrongType : nil
        case "commandTrigger":
            guard case let .string(trigger) = value else { return .wrongType }
            return Config.commandTriggerProblem(trigger) == nil ? nil : .outOfRange
        case "uiLanguage":
            if value == .null { return nil }
            guard case let .string(code) = value else { return .wrongType }
            return InterfaceLanguage.code(forSetting: code, shipped: env.interfaceLanguages) == nil ? .unknownValue : nil
        case "candidateLayout":
            guard case let .string(name) = value else { return .wrongType }
            return CandidateArrangement(rawValue: name) == nil ? .unknownValue : nil
        case "switchKey":
            guard case let .string(name) = value else { return .wrongType }
            return SwitchKey(rawValue: name) == nil ? .unknownValue : nil
        case "chineseCharacters":
            guard case let .string(name) = value else { return .wrongType }
            return ChineseCharacters(rawValue: name) == nil ? .unknownValue : nil
        case "pinyinScheme", "shapeCode":
            guard case let .string(name) = value else { return .wrongType }
            return (key == "pinyinScheme" ? PinyinScheme(rawValue: name) != nil : ShapeCode(setting: name) != nil) ? nil : .unknownValue
        case "suggestionsInsert":
            return insertProblem(value)
        case "redaction":
            guard case let .object(fields) = value else { return .wrongType }
            for (name, field) in fields where name != "customWords" {
                if case .bool = field { continue }
                return .wrongType
            }
            return nil
        case hiddenWordsKey, englishWordsKey, addedEnglishWordsKey, removedCandidatesKey:
            return strings() == nil ? .wrongType : nil
        case commandsKey:
            guard case .array = value, let entries = decodes([CustomCommand.Entry].self, value) else { return .wrongType }
            var names = Set<String>()
            for entry in entries {
                if let command = entry.command {
                    guard command.isValid, names.insert(command.name.lowercased()).inserted else { return .invalidCommand }
                } else {
                    guard let name = entry.unread.flatMap(CustomCommand.Entry.name) else { return .wrongType }
                    guard names.insert(name.lowercased()).inserted else { return .invalidCommand }
                }
            }
            return nil
        case jargonKey, questionsKey:
            guard case let .object(fields) = value, case let .string(hash)? = fields["sha256"], hash.count == 64 else { return .wrongType }
            return nil
        default:
            return .unknownValue
        }
    }

    static func insertProblem(_ value: AIConfig.JSONValue) -> Problem? {
        guard case let .string(name) = value else { return .wrongType }
        return SuggestionsInsert(rawValue: name) == nil ? .unknownValue : nil
    }

    static func decodes<T: Decodable>(_ type: T.Type, _ value: AIConfig.JSONValue) -> T? {
        guard let data = try? JSONEncoder().encode([value]) else { return nil }
        return try? JSONDecoder().decode([T].self, from: data).first
    }

    public static func applying(_ incoming: [String: AIConfig.JSONValue?], to config: Config, environment env: Environment)
        -> (config: Config, applied: [String], rejected: [String: Problem])
    {
        var current = config
        var applied: [String] = []
        var rejected: [String: Problem] = [:]
        for key in incoming.keys.sorted() {
            let value = incoming[key] ?? nil
            if let problem = problem(key, value, environment: env, in: current) {
                rejected[key] = problem
                continue
            }
            var file = AIConfig.encoded(current)
            switch key {
            case "redaction":
                guard case var .object(fields)? = value else { continue }
                if case let .object(old)? = file["redaction"] { fields["customWords"] = old["customWords"] }
                file["redaction"] = .object(fields)
            case hiddenWordsKey:
                guard case var .object(fields)? = file["redaction"] else { continue }
                fields["customWords"] = value
                file["redaction"] = .object(fields)
            case "outputLanguages":
                file[key] = value
                if case let .array(codes)? = value, let first = codes.first { file["outputLanguage"] = first }
            case "inputLanguages":
                file[key] = value
                if let first = value?.strings?.first(where: { Language(rawValue: $0) != nil }) { file["defaultInput"] = .string(first) }
            default:
                if key.hasPrefix(appPrefix) {
                    let app = String(key.dropFirst(appPrefix.count))
                    var apps: [String: AIConfig.JSONValue] = [:]
                    if case let .object(existing)? = file["appProfiles"] { apps = existing }
                    let own = apps.first { $0.key.caseInsensitiveCompare(app) == .orderedSame }?.value
                    for other in apps.keys where other.caseInsensitiveCompare(app) == .orderedSame { apps[other] = nil }
                    let spelled = current.profileKey(for: app) ?? app
                    apps[spelled] = withThisMacsOwn(value, own: own)
                    file["appProfiles"] = .object(apps)
                } else {
                    file[key] = value
                }
            }
            guard let data = try? JSONEncoder().encode(AIConfig.JSONValue.object(file)),
                var next = try? OutsideJSON.decode(Config.self, from: data)
            else {
                rejected[key] = .wrongType
                continue
            }
            if key == commandsKey { next.unconfirmedCommands = next.unconfirmed(after: current) }
            current = next
            applied.append(key)
        }
        if applied.contains(englishWordsKey) || applied.contains(addedEnglishWordsKey) {
            let words = EnglishWords.withAdded(current.englishWords, added: current.addedEnglishWords)
            if words != current.englishWords, !applied.contains(englishWordsKey) { applied.append(englishWordsKey) }
            current.englishWords = words
        }
        return (current, applied, rejected)
    }
}

public struct ICloudSyncSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var settings: Bool
    public var jargon: Bool
    public var learnedWords: Bool
    public var hiddenWords: Bool
    public var recentQuestions: Bool
    public var keys: Bool

    public init(
        enabled: Bool = false, settings: Bool = true, jargon: Bool = true, learnedWords: Bool = true,
        hiddenWords: Bool = false, recentQuestions: Bool = false, keys: Bool = false
    ) {
        self.enabled = enabled
        self.settings = settings
        self.jargon = jargon
        self.learnedWords = learnedWords
        self.hiddenWords = hiddenWords
        self.recentQuestions = recentQuestions
        self.keys = keys
    }

    public var categories: Set<ICloudSync.Category> {
        guard enabled else { return [] }
        var out = Set<ICloudSync.Category>()
        if settings { out.insert(.settings) }
        if jargon { out.insert(.jargon) }
        if learnedWords { out.insert(.learnedWords) }
        if hiddenWords { out.insert(.hiddenWords) }
        if recentQuestions { out.insert(.recentQuestions) }
        return out
    }

    public var syncsKeys: Bool { enabled && keys }

    private enum CodingKeys: String, CodingKey { case enabled, settings, jargon, learnedWords, hiddenWords, recentQuestions, keys }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ICloudSyncSettings()
        func flag(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            (try? c.decodeIfPresent(Bool.self, forKey: key)).flatMap { $0 } ?? fallback
        }
        enabled = flag(.enabled, d.enabled)
        settings = flag(.settings, d.settings)
        jargon = flag(.jargon, d.jargon)
        learnedWords = flag(.learnedWords, d.learnedWords)
        hiddenWords = flag(.hiddenWords, d.hiddenWords)
        recentQuestions = flag(.recentQuestions, d.recentQuestions)
        keys = flag(.keys, d.keys)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(settings, forKey: .settings)
        try c.encode(jargon, forKey: .jargon)
        try c.encode(learnedWords, forKey: .learnedWords)
        try c.encode(hiddenWords, forKey: .hiddenWords)
        try c.encode(recentQuestions, forKey: .recentQuestions)
        if keys != ICloudSyncSettings().keys { try c.encode(keys, forKey: .keys) }
    }
}
