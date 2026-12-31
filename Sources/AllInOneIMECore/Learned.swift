import Foundation

public final class LearnedStore: @unchecked Sendable {
    public static var defaultURL: URL { CorePaths.dataDir.appendingPathComponent("learned.json") }

    public static let picksKept = 500

    public let file: URL?
    public let autocomplete: AutocompleteStore
    public let temperature: TemperatureSupport

    let contents: Locked<Contents>
    private let learns = Locked(initialState: true)
    private let writeWaiting = Locked(initialState: false)
    private let writable: Bool
    private static let writes = DispatchQueue(label: "com.allinoneime.learned.store", qos: .utility)

    public init(file: URL?, autocomplete: AutocompleteStore, temperature: TemperatureSupport) {
        self.file = file
        self.autocomplete = autocomplete
        self.temperature = temperature
        let found = file.map(Self.load) ?? .missing
        contents = Locked(initialState: found.value ?? Contents())
        writable = found.writable
    }

    public var learnsStartingInputs: Bool {
        get { learns.withLock { $0 } }
        set { learns.withLock { $0 = newValue } }
    }

    public func startingInput(in app: String?) -> Input? {
        guard let app, !app.isEmpty else { return nil }
        return contents.withLock { $0.startingInputs[app.lowercased()]?.input }
    }

    @discardableResult
    public func corrected(_ app: String, to input: Input, at date: Date = Date()) -> Bool {
        guard !app.isEmpty, learnsStartingInputs else { return false }
        let key = app.lowercased()
        let learned = contents.withLock { contents -> Bool in
            var streak = contents.streaks[key].flatMap { $0.input == input ? $0 : nil } ?? Streak(input: input, count: 0, last: date)
            streak.count = min(streak.count + 1, Self.inARow)
            streak.last = date
            contents.streaks[key] = streak
            guard streak.count >= Self.inARow, contents.startingInputs[key]?.input != input else { return false }
            contents.startingInputs[key] = StartingInput(app: app, input: input, learned: date)
            return true
        }
        keepSoon()
        return learned
    }

    static let inARow = 2

    @discardableResult
    public func turnTyposOff(in app: String, at date: Date = Date()) -> Bool {
        guard !app.isEmpty else { return false }
        let added = contents.withLock { contents -> Bool in
            guard contents.typosOff[app.lowercased()] == nil else { return false }
            contents.typosOff[app.lowercased()] = TyposOff(app: app, since: date)
            return true
        }
        if added { keepSoon() }
        return added
    }

    public func typosOff(in app: String) -> Bool {
        contents.withLock { $0.typosOff[app.lowercased()] != nil }
    }

    public var typosOffApps: [String] {
        contents.withLock { $0.typosOff.values.sorted { ($0.since, $0.app.lowercased()) < ($1.since, $1.app.lowercased()) }.map(\.app) }
    }

    public var picks: [SuggestionPick] { contents.withLock { $0.picks } }

    public func recordPick(_ pick: SuggestionPick) {
        contents.withLock { $0.picks.append(pick, keepingLast: Self.picksKept) }
        keepSoon()
    }

    @discardableResult
    public func turnSelectionOff(in app: String, at date: Date = Date()) -> Bool {
        guard !app.isEmpty else { return false }
        let added = contents.withLock { contents -> Bool in
            guard contents.selectionOff[app.lowercased()] == nil else { return false }
            contents.selectionOff[app.lowercased()] = SelectionOff(app: app, since: date)
            return true
        }
        if added { keepSoon() }
        return added
    }

    public func selectionOff(in app: String) -> Bool {
        contents.withLock { $0.selectionOff[app.lowercased()] != nil }
    }

    public var selectionOffApps: [String] {
        contents.withLock {
            $0.selectionOff.values.sorted { ($0.since, $0.app.lowercased()) < ($1.since, $1.app.lowercased()) }.map(\.app)
        }
    }

    public func forgetSelectionOff(in app: String) {
        contents.withLock { _ = $0.selectionOff.removeValue(forKey: app.lowercased()) }
        keepSoon()
    }

    public static func selectionOffText(_ app: String, name: (String) -> String) -> String {
        tr("「\(name(app))」里不用选中的文字", "Selection not used in \(name(app))")
    }

    @discardableResult
    public func moveIn(typosOff apps: [String], picks: [SuggestionPick], at date: Date = Date()) -> Bool {
        guard !apps.isEmpty || !picks.isEmpty else { return true }
        let before = contents.withLock { contents -> Contents in
            let before = contents
            for app in apps where !app.isEmpty && contents.typosOff[app.lowercased()] == nil {
                contents.typosOff[app.lowercased()] = TyposOff(app: app, since: date)
            }
            contents.picks = Array((picks + contents.picks).suffix(Self.picksKept))
            return before
        }
        guard file != nil, !flush() else { return true }
        contents.withLock { $0 = before }
        return false
    }

    public func items(appName: (String) -> String?, chinese: ChineseCharacters = .simplified) -> [LearnedItem] {
        let (inputs, typos, picked) = contents.withLock { ($0.startingInputs.values, $0.typosOff.values, $0.picks.count) }
        func name(_ app: String) -> String { appName(app) ?? app }
        func byName(_ a: String, _ b: String) -> Bool { name(a).localizedCaseInsensitiveCompare(name(b)) == .orderedAscending }
        var items: [LearnedItem] = []
        for learned in inputs.sorted(by: { byName($0.app, $1.app) }) {
            items.append(LearnedItem(kind: .startingInput(app: learned.app, input: learned.input)))
        }
        let stopped = autocomplete.learning.apps.filter(\.value.stopped).keys
        for app in stopped.sorted(by: byName) { items.append(LearnedItem(kind: .autocompleteStopped(app: app))) }
        for app in typos.map(\.app).sorted(by: byName) { items.append(LearnedItem(kind: .typosOff(app: app))) }
        if picked > 0 { items.append(LearnedItem(kind: .pickedRows(count: picked))) }
        if spacesMixedText { items.append(LearnedItem(kind: .spacesMixedText)) }
        for model in temperature.models {
            guard let colon = model.firstIndex(of: ":"), let provider = Provider(rawValue: String(model[..<colon])) else { continue }
            items.append(LearnedItem(kind: .noTemperature(provider: provider, model: String(model[model.index(after: colon)...]))))
        }
        return items.map { item in
            var item = item
            item.text = item.kind.text(name, chinese: chinese)
            return item
        }
    }

    public func forget(_ item: LearnedItem) {
        switch item.kind {
        case let .startingInput(app, _):
            contents.withLock { contents in
                contents.startingInputs[app.lowercased()] = nil
                contents.streaks[app.lowercased()] = nil
            }
        case let .autocompleteStopped(app):
            autocomplete.learn { $0.forget(app) }
        case let .typosOff(app):
            contents.withLock { _ = $0.typosOff.removeValue(forKey: app.lowercased()) }
        case .spacesMixedText:
            contents.withLock { $0.mixedSpacing = MixedSpacingHabit() }
        case .pickedRows:
            contents.withLock { $0.picks = [] }
        case let .noTemperature(provider, model):
            temperature.forget(provider, model: model)
        }
        keepSoon()
    }

    public func forgetAll() {
        contents.withLock { $0 = Contents() }
        autocomplete.learn { $0.restart() }
        temperature.forget()
        keepSoon()
    }

    @discardableResult
    public func flush() -> Bool {
        guard file != nil else { return true }
        return Self.writes.sync { write() }
    }

    func keepSoon() {
        guard file != nil else { return }
        let first = writeWaiting.withLock { waiting -> Bool in
            defer { waiting = true }
            return !waiting
        }
        guard first else { return }
        Self.writes.async { self.write() }
    }

    @discardableResult
    private func write() -> Bool {
        writeWaiting.withLock { $0 = false }
        let kept = contents.withLock { $0.written }
        guard let file else { return true }
        guard writable else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Platform.current.files.writePrivate(try encoder.encode(kept), to: file)
            return true
        } catch {
            Self.log.error("learned: not written (\(String(describing: type(of: error))))")
            return false
        }
    }

    private static func load(_ file: URL) -> StoreFile.Found<Contents> {
        let found = StoreFile.load(file) { try JSONDecoder().decode(Contents.self, from: $0) }
        switch found {
        case .unreadable:
            log.error("learned: file not readable; kept as it is, nothing written over it this run")
        case .undecodable:
            guard StoreFile.setAside(file) != nil else {
                log.error("learned: file not decodable and not set aside; nothing written over it this run")
                return .unreadable
            }
            log.error("learned: file not decodable; set aside, starting empty")
            return .missing
        case .missing, .value: break
        }
        return found
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    struct Contents: Codable, Equatable {
        var startingInputs: [String: StartingInput] = [:]
        var streaks: [String: Streak] = [:]
        var typosOff: [String: TyposOff] = [:]
        var picks: [SuggestionPick] = []
        var selectionOff: [String: SelectionOff] = [:]
        var conversations: [String: ConversationLanguage] = [:]
        var mixedSpacing = MixedSpacingHabit()
        var switchHints: [String: Int] = [:]
        var lettersAsTyped: [String: LettersAsTyped] = [:]

        init() {}

        private enum CodingKeys: String, CodingKey {
            case startingInputs, streaks, typosOff, picks, selectionOff, conversations, mixedSpacing, switchHints, lettersAsTyped
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func entries<T: Decodable>(_ key: CodingKeys) -> [String: T] {
                let all = (try? c.decodeIfPresent([String: Lenient<T>].self, forKey: key)).flatMap { $0 } ?? [:]
                return all.compactMapValues(\.value)
            }
            startingInputs = entries(.startingInputs)
            streaks = entries(.streaks)
            typosOff = entries(.typosOff)
            selectionOff = entries(.selectionOff)
            conversations = entries(.conversations)
            switchHints = entries(.switchHints)
            lettersAsTyped = entries(.lettersAsTyped)
            mixedSpacing = (try? c.decodeIfPresent(MixedSpacingHabit.self, forKey: .mixedSpacing)).flatMap { $0 } ?? .init()
            picks = ((try? c.decodeIfPresent([Lenient<SuggestionPick>].self, forKey: .picks)).flatMap { $0 } ?? []).compactMap(\.value)
        }
    }

    struct StartingInput: Codable, Equatable {
        var app: String
        var input: Input
        var learned: Date

        private enum CodingKeys: String, CodingKey { case app, input, learned }

        init(app: String, input: Input, learned: Date) {
            (self.app, self.input, self.learned) = (app, input, learned)
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            app = try c.decode(String.self, forKey: .app)
            guard let input = Input(rawValue: try c.decode(String.self, forKey: .input)) else {
                throw DecodingError.dataCorruptedError(forKey: .input, in: c, debugDescription: "an input this version doesn't know")
            }
            self.input = input
            learned = try c.decode(Date.self, forKey: .learned)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(app, forKey: .app)
            try c.encode(input.rawValue, forKey: .input)
            try c.encode(learned, forKey: .learned)
        }
    }

    struct Streak: Codable, Equatable {
        var input: Input
        var count: Int
        var last: Date

        private enum CodingKeys: String, CodingKey { case input, count, last }

        init(input: Input, count: Int, last: Date) {
            (self.input, self.count, self.last) = (input, count, last)
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let input = Input(rawValue: try c.decode(String.self, forKey: .input)) else {
                throw DecodingError.dataCorruptedError(forKey: .input, in: c, debugDescription: "an input this version doesn't know")
            }
            self.input = input
            count = try c.decode(Int.self, forKey: .count)
            last = try c.decode(Date.self, forKey: .last)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(input.rawValue, forKey: .input)
            try c.encode(count, forKey: .count)
            try c.encode(last, forKey: .last)
        }
    }

    struct TyposOff: Codable, Equatable {
        var app: String
        var since: Date
    }

    struct SelectionOff: Codable, Equatable {
        var app: String
        var since: Date
    }

    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
}

public struct LearnedItem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case startingInput(app: String, input: Input)
        case autocompleteStopped(app: String)
        case typosOff(app: String)
        case pickedRows(count: Int)
        case noTemperature(provider: Provider, model: String)
    }

    public var kind: Kind
    public var text: String

    public init(kind: Kind, text: String = "") {
        self.kind = kind
        self.text = text
    }
}

extension LearnedItem.Kind {
    func text(_ name: (String) -> String, chinese: ChineseCharacters) -> String {
        switch self {
        case let .startingInput(app, input):
            let input = SessionText.inputName(input, language: UIText.language, coding: nil, chinese: chinese)
            return tr("\(name(app))：用\(input)开始", "\(name(app)): starts in \(input)")
        case let .autocompleteStopped(app):
            return tr("续写在「\(name(app))」里停下了", "Autocomplete stopped in \(name(app))")
        case let .typosOff(app):
            return tr("「\(name(app))」里不打错字", "Typos off in \(name(app))")
        case .spacesMixedText:
            return tr("中英文之间自动加空格", "Spaces between Chinese and English")
        case let .pickedRows(count):
            return tr("选过的建议行：\(count)", "Suggestion rows you picked: \(count)")
        case let .noTemperature(_, model):
            return tr("模型 \(model) 不接受 temperature", "Model \(model) doesn't take temperature")
        }
    }
}

extension Config {
    public func startingInput(in app: String?, among usable: [Language], code: Bool, learned: Input?) -> Input {
        if let learned, learned == .code ? code : learned.language.map(usable.contains) == true { return learned }
        return startingInput(in: app, among: usable, code: code)
    }
}
