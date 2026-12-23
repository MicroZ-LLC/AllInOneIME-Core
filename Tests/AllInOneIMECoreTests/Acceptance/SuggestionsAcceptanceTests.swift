import CryptoKit
import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct SuggestionsOneAtATime: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> SuggestionsOneAtATime? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        await SuggestionsTurn.shared.take()
        do {
            try await function()
        } catch {
            await SuggestionsTurn.shared.give()
            throw error
        }
        await SuggestionsTurn.shared.give()
    }
}

actor SuggestionsTurn {
    static let shared = SuggestionsTurn()
    private var taken = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func take() async {
        guard taken else {
            taken = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func give() {
        if waiting.isEmpty { taken = false } else { waiting.removeFirst().resume() }
    }
}

final class SuggestionsClock: @unchecked Sendable {
    private let value = Locked(initialState: Date(timeIntervalSince1970: 1_790_000_000))

    var now: Date { value.withLock { $0 } }
    var timestamp: TimeInterval { now.timeIntervalSinceReferenceDate }

    func advance(_ seconds: TimeInterval) { value.withLock { $0 = $0.addingTimeInterval(seconds) } }
}

final class FakeCompletionRuntime: CompletionRuntime, @unchecked Sendable {
    enum Answer: Sendable {
        case output(Data)
        case failure(String)
    }

    struct Call: Sendable {
        var kind: Kind
        var text: String?
        var call: CompletionCall
    }

    enum Kind: Sendable { case load, query }

    private struct State {
        var lists: [String: Answer] = [:]
        var queryAnswers: [String: Answer] = [:]
        var queryDefault: Answer = .output(Data(#"{"items":[]}"#.utf8))
        var holdQueries = false
        var holdLoads = false
        var calls: [Call] = []
        var held: [Int: CheckedContinuation<Void, Error>] = [:]
        var heldKeys: [Int: String] = [:]
        var cancelledBeforeHeld: Set<Int> = []
        var cancelled: [String] = []
        var finished: [Int] = []
        var running: [Int: Kind] = [:]
        var mostInFlight = 0
        var mostQueriesInFlight = 0
        var nextID = 0
    }

    private let state = Locked(initialState: State())

    func list(_ source: String, _ answer: Answer) { state.withLock { $0.lists[source] = answer } }
    func list(_ source: String, items: [CompletionItem], fetchedAt: Date? = nil) {
        list(source, .output(SuggestionsJSON.list(items, fetchedAt: fetchedAt)))
    }
    func query(_ text: String, _ answer: Answer) { state.withLock { $0.queryAnswers[text] = answer } }
    func query(_ text: String, items: [CompletionItem]) { query(text, .output(SuggestionsJSON.list(items))) }

    var holdQueries: Bool {
        get { state.withLock { $0.holdQueries } }
        set { state.withLock { $0.holdQueries = newValue } }
    }
    var holdLoads: Bool {
        get { state.withLock { $0.holdLoads } }
        set { state.withLock { $0.holdLoads = newValue } }
    }

    var calls: [Call] { state.withLock { $0.calls } }
    var loads: [CompletionCall] { calls.filter { $0.kind == .load }.map(\.call) }
    var queries: [String] { calls.filter { $0.kind == .query }.compactMap(\.text) }
    var queryCalls: [CompletionCall] { calls.filter { $0.kind == .query }.map(\.call) }
    var cancelled: [String] { state.withLock { $0.cancelled } }
    var mostInFlight: Int { state.withLock { $0.mostInFlight } }
    var mostQueriesInFlight: Int { state.withLock { $0.mostQueriesInFlight } }
    var waiting: [String] { state.withLock { state in state.held.keys.sorted().compactMap { state.heldKeys[$0] } } }

    func release(_ key: String) {
        let continuations = state.withLock { state -> [CheckedContinuation<Void, Error>] in
            let ids = state.heldKeys.filter { $0.value == key }.map(\.key)
            return ids.compactMap { state.held.removeValue(forKey: $0) }
        }
        for continuation in continuations { continuation.resume() }
    }

    func releaseAll() {
        let continuations = state.withLock { state -> [CheckedContinuation<Void, Error>] in
            defer { state.held = [:] }
            return Array(state.held.values)
        }
        for continuation in continuations { continuation.resume() }
    }

    func load(_ call: CompletionCall) async throws -> Data {
        try await answer(.load, text: nil, call)
    }

    func query(_ text: String, _ call: CompletionCall) async throws -> Data {
        try await answer(.query, text: text, call)
    }

    private func answer(_ kind: Kind, text: String?, _ call: CompletionCall) async throws -> Data {
        let key = text ?? "load:" + call.source.name
        let (id, hold) = state.withLock { state -> (Int, Bool) in
            state.calls.append(Call(kind: kind, text: text, call: call))
            state.nextID += 1
            state.running[state.nextID] = kind
            state.mostInFlight = max(state.mostInFlight, state.running.count)
            state.mostQueriesInFlight = max(state.mostQueriesInFlight, state.running.values.filter { $0 == .query }.count)
            state.heldKeys[state.nextID] = key
            return (state.nextID, kind == .query ? state.holdQueries : state.holdLoads)
        }
        defer { _ = state.withLock { $0.running.removeValue(forKey: id) } }
        if hold {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let cancelledAlready = state.withLock { state -> Bool in
                        if state.cancelledBeforeHeld.remove(id) != nil { return true }
                        state.held[id] = continuation
                        return false
                    }
                    if cancelledAlready { continuation.resume(throwing: CancellationError()) }
                }
            } onCancel: {
                let continuation = state.withLock { state -> CheckedContinuation<Void, Error>? in
                    state.cancelled.append(key)
                    state.running.removeValue(forKey: id)
                    guard let continuation = state.held.removeValue(forKey: id) else {
                        state.cancelledBeforeHeld.insert(id)
                        return nil
                    }
                    return continuation
                }
                continuation?.resume(throwing: CancellationError())
            }
        }
        let reply = state.withLock { state -> Answer in
            switch kind {
            case .load: return state.lists[call.source.name] ?? .failure("no list for \(call.source.name)")
            case .query: return state.queryAnswers[text ?? ""] ?? state.queryDefault
            }
        }
        switch reply {
        case let .output(data): return data
        case let .failure(message): throw SuggestionsTestError.scriptFailed(message)
        }
    }
}

enum SuggestionsTestError: Error, Equatable {
    case scriptFailed(String)
}

enum SuggestionsJSON {
    static func list(_ items: [CompletionItem], fetchedAt: Date? = nil) -> Data {
        let list = CompletionList(items: items, fetchedAt: fetchedAt.map { $0.timeIntervalSince1970.rounded() })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(list)) ?? Data()
    }
}

enum SuggestionsFixtures {
    static func url(_ name: String, _ ext: String = "json", in folder: String = "") throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext,
                                       subdirectory: "Fixtures/Suggestions" + (folder.isEmpty ? "" : "/" + folder)))
    }

    static func data(_ name: String, _ ext: String = "json", in folder: String = "") throws -> Data {
        try Data(contentsOf: url(name, ext, in: folder))
    }

    static func output(_ name: String) throws -> Data { try data(name, in: "outputs") }

    static func tooManyItems() -> Data {
        SuggestionsJSON.list((1...CompletionList.maxItems + 1).map { CompletionItem(match: "#\($0)") })
    }

    static func tooManyBytes() -> Data {
        let title = String(repeating: "x", count: 1000)
        return SuggestionsJSON.list((1...4500).map { CompletionItem(match: "#\($0)", title: title) })
    }
}

enum SuggestionsPlugins {
    static let script = """
        function load(ctx) { return { items: [] }; }
        function query(text, ctx) { return { items: [] }; }
        """

    static func githubManifest(hosts: [String] = ["api.github.com"], minChars: Int = 1, query: Bool = true,
                               insert: String = #"{ "default": "{arg}", "chat": ["{arg} {url}", "{arg}"], "terminal": "{match}" }"#,
                               extra: String = "") -> String {
        """
        { "name": "github", "version": "1.0.0", "type": "script", "script": "main.js",
          "hosts": \(json(hosts)),
          "preferences": [
            { "name": "repos", "type": "text", "title": {"en": "Repositories", "zh": "仓库"},
              "placeholder": "owner/repo, owner/other", "default": "octo-org/octo-repo" },
            { "name": "token", "type": "password", "title": {"en": "Token (optional, for private repos)", "zh": "Token（可选，私有仓库用）"} } ],
          "completions": [
            { "name": "issues", "title": {"en": "GitHub issues", "zh": "GitHub issue"},
              "prefix": "#", "minChars": \(minChars), "compare": "prefix",
              "list": true, "refresh": "15m",
              "query": \(query), "queryMinChars": 2,
              "insert": \(insert) }\(extra) ] }
        """
    }

    static let trackerManifest = """
        { "name": "tracker", "version": "1.0.0", "type": "script", "script": "main.js", "hosts": ["tracker.example.com"],
          "completions": [
            { "name": "tickets", "title": "Tickets", "prefix": "PROJ-", "list": true, "insert": { "default": "{match}" } } ] }
        """

    static let awsManifest = """
        { "name": "aws", "version": "1.0.0", "type": "script", "script": "main.js", "hosts": [],
          "completions": [
            { "name": "accounts", "title": "AWS accounts", "compare": "exact", "list": true, "refresh": "1h",
              "insert": { "default": "{match} ({alias})" } } ] }
        """

    static func json(_ strings: [String]) -> String {
        "[" + strings.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    }

    static func install(_ manifest: String, script: String = script, in folder: URL) throws -> InstalledPlugin? {
        let data = Data(manifest.utf8)
        let name = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["name"] as? String)
        let plugins = folder.appendingPathComponent("plugins", isDirectory: true)
        let directory = plugins.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("plugin.json"))
        try Data(script.utf8).write(to: directory.appendingPathComponent("main.js"))
        return PluginStore.load(from: plugins).plugins.first { $0.name == name }
    }

    static func approval(_ plugin: InstalledPlugin, _ source: String) -> CompletionSourceApproval {
        let script = (plugin.scriptURL.flatMap { try? Data(contentsOf: $0) }) ?? Data()
        let sha = SHA256.hash(data: script).map { String(format: "%02x", $0) }.joined()
        let declared = plugin.manifest.completions.first { $0.name == source }
        return CompletionSourceApproval(plugin: plugin.name, source: source, hosts: plugin.manifest.hosts,
                                        query: declared?.query ?? false, scriptSHA256: sha,
                                        terms: declared.map(CompletionSourceApproval.Terms.init))
    }
}

enum SuggestionsItems {
    static func issue(_ number: Int, _ title: String) -> CompletionItem {
        CompletionItem(match: "#\(number)", title: title, arg: "#\(number)",
                       variables: ["url": "https://github.com/octo-org/octo-repo/issues/\(number)"])
    }

    static let issues = [
        issue(7001, "Crash when the panel opens at the screen's edge"),
        issue(7002, "Settings: a switch per app"),
        issue(7090, "Docs: how to write a plugin"),
        issue(7100, "Typing lag in long documents"),
        issue(789, "Dark mode colors"),
        issue(8001, "Release checklist"),
    ]

    static let accounts = [
        CompletionItem(match: "123456789012", title: "prod", variables: ["alias": "prod"]),
        CompletionItem(match: "111122223333", title: "staging", variables: ["alias": "staging"]),
        CompletionItem(match: "444455556666", title: "sandbox", variables: ["alias": "sandbox"]),
    ]

}

final class SuggestionsWorld: @unchecked Sendable {
    var config: Config
    var switches = SuggestionsSettings()
    var translateAsYouType = false
    var picks: [SuggestionPick] = []
    private(set) var recordedPicks: [SuggestionPick] = []
    var packs: [CodingLanguagePack] = []
    var plugins: [InstalledPlugin] = []
    var englishDictionary: EnglishDictionary?
    private(set) var learned: [String] = []
    var pointerUsed = false
    var secureInputAnywhere = false
    var cacheFolder: URL?
    let runtime = FakeCompletionRuntime()
    let clock = SuggestionsClock()
    let store = SuggestionsStore()
    let preferenceValues = Locked<[String: [String: String]]>(initialState: [:])
    let statuses = Locked<[CompletionSourceStatus]>(initialState: [])
    let typedOnce = EnglishWords.TypedOnce()
    let folder: URL

    init(input: Language = .english) {
        config = .default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.defaultInput = input
        config.claudeInBackground = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("suggestions-\(UUID().uuidString)", isDirectory: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    @discardableResult
    func github(items: [CompletionItem] = SuggestionsItems.issues, fetchedAt: Date? = nil, enable: Bool = true,
                manifest: String = SuggestionsPlugins.githubManifest()) throws -> InstalledPlugin {
        let plugin = try #require(try SuggestionsPlugins.install(manifest, in: folder))
        plugins.removeAll { $0.name == plugin.name }
        plugins.append(plugin)
        runtime.list("issues", items: items, fetchedAt: fetchedAt)
        if enable { self.enable(plugin, "issues") }
        return plugin
    }

    @discardableResult
    func aws() throws -> InstalledPlugin {
        let plugin = try #require(try SuggestionsPlugins.install(SuggestionsPlugins.awsManifest, in: folder))
        plugins.append(plugin)
        runtime.list("accounts", items: SuggestionsItems.accounts)
        enable(plugin, "accounts")
        return plugin
    }

    func enable(_ plugin: InstalledPlugin, _ source: String) {
        switches.enabled.removeAll { $0.plugin == plugin.name && $0.source == source }
        switches.enabled.append(SuggestionsPlugins.approval(plugin, source))
    }

    func disable(_ plugin: String, _ source: String) {
        switches.enabled.removeAll { $0.plugin == plugin && $0.source == source }
    }

    var lastStatus: CompletionSourceStatus? { statuses.withLock { $0.last } }

    func services(engine: PinyinEngine) -> SessionServices {
        var services = SessionServices(loadSettings: { self.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.plugins = { _ in self.plugins }
        services.englishDictionary = { self.englishDictionary }
        services.learnEnglishWord = { self.learned.append($0) }
        services.englishTypedOnce = typedOnce
        services.pointerUsedWithin = { _ in self.pointerUsed }
        services.secureInputActive = { self.secureInputAnywhere }
        let (clock, preferences, statuses) = (clock, preferenceValues, statuses)
        services.uptime = { clock.now.timeIntervalSinceReferenceDate }
        var suggestions = SuggestionsServices()
        suggestions.store = store
        suggestions.runtime = runtime
        suggestions.settings = { self.switches }
        suggestions.now = { clock.now }
        suggestions.cacheFolder = cacheFolder
        suggestions.preferences = { plugin in preferences.withLock { $0[plugin.name] ?? [:] } }
        suggestions.codingPacks = { self.packs }
        suggestions.translateAsYouType = { self.translateAsYouType }
        suggestions.setTranslateAsYouType = { self.translateAsYouType = $0 }
        suggestions.loadPicks = { self.picks }
        suggestions.recordPick = { pick in
            self.recordedPicks.append(pick)
            self.picks.append(pick)
        }
        suggestions.reportStatus = { status in statuses.withLock { $0.append(status) } }
        services.suggestions = suggestions
        return services
    }

    func addCode(_ language: String, packs: [CodingLanguagePack]) {
        config.codingLanguage = language
        self.packs = packs
    }

    func codeField(app: String = "com.example.editor", terminal: Bool = false,
                   _ adjust: (inout SessionServices) -> Void = { _ in }) -> SuggestionsField {
        config.changeProfile(for: app) { $0.startingInput = .code }
        return field(app: app, terminal: terminal, adjust)
    }

    func field(app: String = "com.example.editor", terminal: Bool = false, passwordField: Bool = false,
               engine: PinyinEngine = PunctuatingEngine(), _ adjust: (inout SessionServices) -> Void = { _ in }) -> SuggestionsField {
        var services = services(engine: engine)
        adjust(&services)
        let host = FakeHost(services: services)
        host.app = app
        host.terminal = terminal
        if passwordField {
            host.send(.focus(FieldInfo(app: app, terminal: terminal, secure: true)))
        } else {
            host.focus()
        }
        return SuggestionsField(host: host, world: self)
    }
}

final class SuggestionsTimers {
    var started: [TimerID: Date] = [:]
    var seen = 0
}

struct SuggestionsField {
    let host: FakeHost
    let world: SuggestionsWorld
    let timers = SuggestionsTimers()

    var document: String { host.document }

    @discardableResult
    func press(_ key: KeyEvent) -> Bool {
        let handled = host.press(key)
        if !handled, key.key == .character || key.key == .space, let text = key.printableText {
            host.document += text
        }
        noteTimers()
        return handled
    }

    @discardableResult
    func pick(at index: Int) -> Bool {
        var handled = true
        for _ in 0..<max(rows.count, 1) where host.panel?.highlighted != index {
            handled = press(SuggestionKeys.down) && handled
        }
        return press(SuggestionKeys.enter) && handled
    }

    func type(_ text: String) {
        for character in text { press(SuggestionKeys.key(character)) }
    }

    var rows: [PanelModel.Row] { host.panel?.rows ?? [] }

    func shown(_ candidates: [String]) -> [String] {
        rows.map { row in
            let haystack = row.text + "\u{1}" + row.comment
            return candidates.sorted { $0.count > $1.count }.first { SuggestionsField.contains(haystack, token: $0) } ?? "?"
        }
    }

    var issuesShown: [String] { rows.compactMap { SuggestionsField.firstIssue(in: $0.text + "\u{1}" + $0.comment) } }

    static func firstIssue(in text: String) -> String? {
        let characters = Array(text)
        for (index, character) in characters.enumerated() where character == "#" {
            if index > 0, isTokenCharacter(characters[index - 1]) { continue }
            var end = index + 1
            while end < characters.count, characters[end].isASCII, characters[end].isNumber { end += 1 }
            guard end > index + 1, end == characters.count || !isTokenCharacter(characters[end]) else { continue }
            return String(characters[index..<end])
        }
        return nil
    }

    static func contains(_ text: String, token: String) -> Bool {
        var searchStart = text.startIndex
        while let range = text.range(of: token, range: searchStart..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !(before.map(isTokenCharacter) ?? false), !(after.map(isTokenCharacter) ?? false) { return true }
            searchStart = text.index(after: range.lowerBound)
        }
        return false
    }

    static func isTokenCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "._-@#".contains(character)
    }

    var footer: String { (host.panel?.footer ?? "") + " " + (host.panel?.detail ?? "") }

    @discardableResult
    func settle(timeout: TimeInterval = FakeHost.patience, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var last = Date()
        while true {
            fireTimers()
            if host.settle(timeout: 0.01, until: condition) { return true }
            let now = Date()
            world.clock.advance(now.timeIntervalSince(last))
            last = now
            if now >= deadline {
                fireTimers()
                return host.settle(timeout: 0, until: condition)
            }
        }
    }

    func idle(_ seconds: TimeInterval = 0.3) { settle(timeout: seconds) { false } }

    func idleWithoutTime(_ seconds: TimeInterval = 0.2) { host.settle(timeout: seconds) { false } }

    @discardableResult
    func waitForIssues(_ expected: [String], timeout: TimeInterval = FakeHost.patience) -> Bool {
        settle(timeout: timeout) { issuesShown == expected }
    }

    func noteTimers() {
        let outputs = host.outputs
        guard outputs.count > timers.seen else { return }
        for output in outputs[timers.seen...] {
            if case let .startTimer(id, _) = output { timers.started[id] = world.clock.now }
        }
        timers.seen = outputs.count
    }

    func fireTimers() {
        for _ in 0..<10 {
            noteTimers()
            let now = world.clock.now
            let due = { (id: TimerID) -> Bool in
                (timers.started[id] ?? now).addingTimeInterval(host.timerDelays[id] ?? 0) <= now
            }
            guard host.timers.contains(where: due) else { return }
            host.fireTimers(where: due)
        }
        noteTimers()
    }

    func pause(_ seconds: TimeInterval) {
        noteTimers()
        world.clock.advance(seconds)
        fireTimers()
        host.settle(timeout: 0.05) { false }
        fireTimers()
    }

    func holdShift(for seconds: TimeInterval = 1.2) {
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
        noteTimers()
        world.clock.advance(seconds)
        fireTimers()
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: world.clock.timestamp))
        noteTimers()
    }

    func tapShift() {
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: world.clock.timestamp))
        noteTimers()
        world.clock.advance(0.1)
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: world.clock.timestamp))
        noteTimers()
    }
}

extension SuggestionsField: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: ["document": document, "marked": host.marked, "rows": rows.map { $0.text + " · " + $0.comment },
                                "footer": footer], displayStyle: .struct)
    }
}

extension SuggestionsWorld: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: ["codingLanguage": config.codingLanguage as Any, "packs": packs.map(\.language),
                                "translateAsYouType": translateAsYouType, "learned": learned,
                                "recordedPicks": recordedPicks.map(\.match), "now": clock.now], displayStyle: .class)
    }
}

extension FakeCompletionRuntime: CustomReflectable {
    var customMirror: Mirror {
        Mirror(self, children: ["calls": calls.map { $0.kind == .load ? "load(\($0.call.source.name))" : "query(\($0.text ?? ""))" },
                                "cancelled": cancelled], displayStyle: .class)
    }
}

extension FakeHost: CustomReflectable {
    public var customMirror: Mirror {
        Mirror(self, children: ["document": document, "marked": marked, "rows": (panel?.rows ?? []).map(\.text)], displayStyle: .class)
    }
}

enum SuggestionKeys {
    private static let codes: [Character: UInt16] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
        "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10, "t": 0x11, "o": 0x1F, "u": 0x20, "i": 0x22,
        "p": 0x23, "l": 0x25, "j": 0x26, "k": 0x28, "n": 0x2D, "m": 0x2E,
        "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
        "-": 0x1B, "=": 0x18, "[": 0x21, "]": 0x1E, ";": 0x29, "'": 0x27, ",": 0x2B, ".": 0x2F, "/": 0x2C, "`": 0x32,
    ]
    private static let shifted: [Character: Character] = [
        "#": "3", "@": "2", "!": "1", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0", "_": "-",
        "+": "=", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`", "{": "[", "}": "]",
    ]

    static func key(_ character: Character) -> KeyEvent {
        switch character {
        case " ": return space
        case "\n": return enter
        case "\t": return tab
        case "＃": return KeyEvent(keyCode: 0x14, characters: "＃", charactersIgnoringModifiers: "＃", modifiers: .shift)
        default: break
        }
        let text = String(character)
        if let base = shifted[character], let code = codes[base] {
            return KeyEvent(keyCode: code, characters: text, charactersIgnoringModifiers: text, modifiers: .shift)
        }
        if character.isUppercase, let code = codes[Character(character.lowercased())] {
            return KeyEvent(keyCode: code, characters: text, charactersIgnoringModifiers: text, modifiers: .shift)
        }
        return KeyEvent(keyCode: codes[character] ?? 0, characters: text)
    }

    static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    static let shiftTab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t", modifiers: .shift)
    static let enter = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
    static let space = KeyEvent(keyCode: VirtualKey.space, characters: " ")
    static let escape = KeyEvent(keyCode: VirtualKey.escape, characters: "\u{1B}")
    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let down = KeyEvent(keyCode: VirtualKey.down, characters: "\u{F701}")
    static let up = KeyEvent(keyCode: VirtualKey.up, characters: "\u{F700}")
    static let left = KeyEvent(keyCode: 0x7B, characters: "\u{F702}")
    static let right = KeyEvent(keyCode: 0x7C, characters: "\u{F703}")
    static let home = KeyEvent(keyCode: 0x73, characters: "\u{F729}")
    static let end = KeyEvent(keyCode: 0x77, characters: "\u{F72B}")
    static let commandV = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)

    static func digit(_ n: Int) -> KeyEvent { key(Character(String(n))) }
}

final class PunctuatingEngine: PinyinEngine {
    var dictionary = ["nihao": ["你好", "拟好"], "wo": ["我", "窝"], "zai": ["在", "再"]]
    var fullWidth = false
    private var input = ""
    private var ascii = false
    private var pending: String?

    init(fullWidth: Bool = false) { self.fullWidth = fullWidth }

    private var words: [String] { input.isEmpty ? [] : dictionary[input] ?? [input] }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        if ascii { return false }
        let composing = !input.isEmpty
        switch keycode {
        case 0x61...0x7A:
            input.append(Character(Unicode.Scalar(UInt8(keycode))))
            return true
        case RimeKey.space where composing:
            emit(words[0])
            input = ""
            return true
        case 0x31...0x35 where composing:
            let index = Int(keycode - 0x31)
            if words.indices.contains(index) {
                emit(words[index])
                input = ""
            }
            return true
        case RimeKey.returnKey where composing:
            emit(input)
            input = ""
            return true
        case RimeKey.backSpace where composing:
            input.removeLast()
            return true
        case RimeKey.escape where composing:
            input = ""
            return true
        case 0x23:
            if composing { emit(words[0]) }
            input = ""
            emit(fullWidth ? "＃" : "#")
            return true
        default:
            return composing
        }
    }

    private func emit(_ text: String) { pending = (pending ?? "") + text }

    func takeCommit() -> String? {
        defer { pending = nil }
        return pending
    }

    func snapshot() -> EngineSnapshot {
        EngineSnapshot(isComposing: !input.isEmpty, preedit: input, cursor: input.count,
                       candidates: words.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                       highlighted: 0, isAsciiMode: ascii)
    }

    func selectCandidate(onPage index: Int) -> Bool {
        guard words.indices.contains(index) else { return false }
        emit(words[index])
        input = ""
        return true
    }

    func commitComposition() -> String? {
        guard !input.isEmpty else { return nil }
        emit(words[0])
        input = ""
        return takeCommit()
    }

    var rawInput: String { input }
    func clearComposition() { input = "" }
    func setAsciiMode(_ on: Bool) { ascii = on }
}

enum SuggestionsApps {
    static let editor = "com.example.editor"
    static let slack = "com.tinyspeck.slackmacgap"
    static let weChat = "com.tencent.xinWeChat"
    static let chrome = "com.google.Chrome"
    static let remoteDesktop = "com.microsoft.rdc.macos"
    static let virtualMachine = "com.parallels.desktop.console"
    static let sshClient = "com.termius-dmg.mac"
    static let vsCode = "com.microsoft.VSCode"

    static let chat = [slack, weChat, "com.microsoft.teams2", "com.hnc.Discord", chrome, "com.microsoft.edgemac",
                       "com.brave.Browser", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
                       "win:chrome.exe", "win:msedge.exe", "win:slack.exe"]
    static let codeEditors = ["com.apple.dt.Xcode", vsCode, "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf",
                              "dev.zed.Zed", "com.panic.Nova", "com.sublimetext.4", "com.jetbrains.intellij",
                              "com.jetbrains.pycharm", "win:Code.exe"]
    static let noRows = ["com.raycast.macos", "com.runningwithcrayons.Alfred", "com.apple.Spotlight", "at.obdev.LaunchBar",
                         remoteDesktop, virtualMachine, sshClient, "win:mstsc.exe"]
    static let ordinary = [editor, "com.apple.TextEdit", "com.apple.mail", "com.apple.Notes", "win:notepad.exe"]
}
