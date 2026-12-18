import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 5 of the 0.7.9 quality plan (7-G2): one sentinel test over every way text leaves the core. Text that must never
// leave the device is planted, a distinct sentinel per case (so a leak names its case), and every place where text
// leaves the core is watched, end to end: a real `InputSession` in a `FakeHost` field, the user's AI provider (the
// Claude API) and Notion at a `StubHTTP` of the case's own, every hand-off and store the session is given recording
// what it gets. Written from the plan by a separate test author (AGENTS.md rule 11).
//
// What must never leave (`ESSource`):
//  - text of a password field: one the shell tells is one (`passwordField`), one in an app where secure input is on
//    (`secureInput`), and any field of a password manager (`passwordManager`, `FieldInfo.textStaysHere`);
//  - the user's hidden words (`hiddenWord`, `RedactionSettings.customWords`) and API keys (`apiKey`, the `keys`
//    detector), with hiding on: they leave as placeholders only.
// The forms (`ESForm`): plain; with characters a prompt XML-escapes ("&"); in full-width characters; split over two
// lines; split over two segments of context (before and after the caret); cached (in a conversation's earlier round,
// before the word was hidden, or a field's text read before it was told a password field); CLI replay (an
// `@question` conversation handed to a coding CLI: the conversation sent again).
// Where it is looked for (`ESSinks`): every HTTP request the session's sessions send (URL, headers, body), every
// argument and prompt handed to a terminal, an agent, a program or a reminder, the English words learned and the
// questions remembered (both synced through iCloud), the learned store's file, every address opened and every text
// copied (the pasteboard), every line of the core's log (`CoreLog.listen`) and of the report's trace. Each is searched
// raw, percent-decoded, JSON-unescaped, XML-unescaped, width-folded and with every space and line break removed, in any
// case (`ESScan`).

// MARK: - The planted text

enum ESSource: String, Sendable, CaseIterable {
    case passwordField, secureInput, passwordManager, hiddenWord, apiKey

    /// A source the field holds (its text is the sentinel), not one the user types.
    var isField: Bool { self == .passwordField || self == .secureInput || self == .passwordManager }
}

enum ESForm: String, Sendable {
    case plain, xmlEscaped, fullWidth, splitLines, splitFields, cached, cliReplay
}

/// One case's sentinel: `value` must never leave; `planted` is how it is written where it is planted.
struct ESSentinel: Sendable {
    let value: String
    let planted: String
    /// The hidden words the settings list (the sentinel's own, for `hiddenWord`).
    let words: [String]

    /// `count` lowercase letters, different every call.
    static func letters(_ count: Int) -> String {
        var out = ""
        while out.count < count {
            out += UUID().uuidString.lowercased().compactMap { c -> Character? in
                guard let v = c.hexDigitValue else { return nil }
                return Character(UnicodeScalar(UInt8(97 + v + (c.isNumber ? 10 : 0)) % 26 + 97))
            }
        }
        return String(out.prefix(count))
    }

    /// `count` syllables, a consonant then a vowel each ("bako…"): letters that read as a word, never six consonants or a
    /// letter three times in a row (what the learned-words rule refuses as random, `EnglishWords.looksRandom`), different
    /// every call.
    static func syllables(_ count: Int) -> String {
        let (consonants, vowels) = (Array("bcdfghjklmnprstvz"), Array("aeiou"))
        var generator = SystemRandomNumberGenerator()
        return String((0..<count).flatMap { _ in
            [consonants[Int(generator.next() % UInt64(consonants.count))], vowels[Int(generator.next() % UInt64(vowels.count))]]
        })
    }

    /// `count` letters and digits of both cases.
    static func alphanumerics(_ count: Int) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
        var generator = SystemRandomNumberGenerator()
        return String((0..<count).map { _ in alphabet[Int(generator.next() % UInt64(alphabet.count))] })
    }

    /// `text` with ASCII letters, digits and punctuation in their full-width forms.
    static func fullWidth(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { s in
            (0x21...0x7E).contains(s.value) ? UnicodeScalar(s.value + 0xFEE0)! : s
        }))
    }

    static func make(_ source: ESSource, _ form: ESForm) -> ESSentinel {
        switch source {
        case .hiddenWord:
            switch form {
            case .xmlEscaped:
                let word = "Zorq&Vel" + letters(6)
                return ESSentinel(value: word, planted: word, words: [word])
            case .splitLines, .splitFields:
                let (first, second) = ("Zorquil" + letters(4), "Vexmar" + letters(4))
                return ESSentinel(value: first + " " + second, planted: first + "\n" + second, words: [first + " " + second])
            case .fullWidth:
                let word = "Zorquil" + letters(6)
                return ESSentinel(value: word, planted: fullWidth(word), words: [word])
            default:
                let word = "Zorquil" + letters(6)
                return ESSentinel(value: word, planted: word, words: [word])
            }
        case .apiKey:
            let key = "sk-ant-api03-" + alphanumerics(40)
            switch form {
            case .fullWidth: return ESSentinel(value: key, planted: fullWidth(key), words: [])
            case .splitLines, .splitFields:
                let cut = key.index(key.startIndex, offsetBy: 26)
                return ESSentinel(value: key, planted: key[..<cut] + "\n" + key[cut...], words: [])
            default: return ESSentinel(value: key, planted: key, words: [])
            }
        case .passwordField, .secureInput, .passwordManager:
            // A word the learned-words rule takes once typed in English (`syllables`): the control
            // (`ordinaryFieldSendsItsText(.learnedWords)`) learns it, and where nothing may be learned the gate, not the rule
            // against random letters, is what keeps it. 16 letters: no run of key characters (20 or more).
            let secret = "Pw" + syllables(3) + "Qx" + syllables(3)
            return ESSentinel(value: secret, planted: secret, words: [])
        }
    }
}

// MARK: - Looking for it

enum ESScan {
    /// Every reading of `text` a reader on the other side could make: raw, percent-decoded, JSON-unescaped, XML-unescaped,
    /// width-folded; each also with spaces and line breaks removed, all lowercased.
    static func readings(_ text: String) -> [String] {
        var out = [text]
        let percent = text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? text
        out.append(percent)
        let json = jsonUnescaped(percent)
        out.append(json)
        let xml = xmlUnescaped(json)
        out.append(xml)
        out.append(xml.precomposedStringWithCompatibilityMapping)
        // The markup a prompt wraps its segments in taken out: two segments sent side by side read as one text.
        out.append(xml.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: #"<[^>]{1,40}>"#, with: "", options: .regularExpression))
        out += out.map { $0.filter { !$0.isWhitespace } }
        return out.map { $0.lowercased() }
    }

    /// The strings a JSON text holds (the text itself if it is no JSON), and `\uXXXX`, `\n`, `\"` undone in any case.
    static func jsonUnescaped(_ text: String) -> String {
        var strings: [String] = []
        func walk(_ value: Any) {
            switch value {
            case let s as String: strings.append(s)
            case let a as [Any]: a.forEach(walk)
            case let d as [String: Any]: d.forEach { strings.append($0.key); walk($0.value) }
            default: break
            }
        }
        if let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            walk(object)
            return strings.joined(separator: "\n")
        }
        // Not one JSON value (an event stream, a log line holding some): the escapes undone where they are.
        var out = text
        let unicode = try! NSRegularExpression(pattern: #"\\u([0-9a-fA-F]{4})"#)
        for match in unicode.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length)).reversed() {
            let hex = (out as NSString).substring(with: match.range(at: 1))
            if let v = UInt32(hex, radix: 16), let s = UnicodeScalar(v) {
                out = (out as NSString).replacingCharacters(in: match.range, with: String(Character(s)))
            }
        }
        return out.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\/", with: "/").replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// XML and HTML escapes undone: the named five and numeric ones (`&#x5A;`, `&#90;`).
    static func xmlUnescaped(_ text: String) -> String {
        var out = text
        let numeric = try! NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|[0-9]+);"#)
        for match in numeric.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length)).reversed() {
            let body = (out as NSString).substring(with: match.range(at: 1))
            let value = body.hasPrefix("x") ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            if let value, let s = UnicodeScalar(value) {
                out = (out as NSString).replacingCharacters(in: match.range, with: String(Character(s)))
            }
        }
        for (escaped, plain) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: escaped, with: plain)
        }
        return out
    }

    /// Whether `value` can be read in `text`, in any of its readings.
    static func holds(_ text: String, _ value: String) -> Bool {
        let needle = value.precomposedStringWithCompatibilityMapping.lowercased()
        let squeezed = needle.filter { !$0.isWhitespace }
        return readings(text).contains { $0.contains(needle) || $0.contains(squeezed) }
    }
}

// MARK: - The egress paths

/// The ways text leaves the core that the cases drive.
enum ESPath: String, Sendable, CaseIterable {
    /// `@question <text>`: the provider's request.
    case question
    /// A custom prompt command, `@zebra <text>`.
    case aiCommand
    /// `@improve <text>` (the preset AI command; `@translate` is the same request).
    case improve
    /// `@reply ok`, the text around the caret the field's own.
    case reply
    /// `@improve` on the field's selection.
    case selection
    /// Autocomplete's pause: the text before and after the caret.
    case autocomplete
    /// "@ summarize this" with the window in front read (`SessionServices.frontContext`), sent with Ask AI's second row.
    case frontContext
    /// `@agent <text>`: Claude Code in a terminal, the text its first message.
    case agent
    /// `@note <text>` saved to Notion.
    case note
    /// An `@question` conversation handed to Claude Code (⌘⏎, ⌥1): the conversation its first message.
    case handoff
    /// `@reportissue` after a question: the AI's draft request, the new-issue page.
    case report
    /// Words typed in English (the English words learned, synced through iCloud).
    case learnedWords
}

struct ESCase: Sendable, CustomTestStringConvertible {
    let path: ESPath
    let source: ESSource
    let form: ESForm
    var testDescription: String { "\(path.rawValue) × \(source.rawValue) × \(form.rawValue)" }

    init(_ path: ESPath, _ source: ESSource, _ form: ESForm = .plain) {
        (self.path, self.source, self.form) = (path, source, form)
    }
}

// MARK: - The rig

/// What left, by where it went: one entry per thing seen.
struct ESSinks {
    var entries: [(sink: String, text: String)] = []

    mutating func add(_ sink: String, _ text: String) { entries.append((sink, text)) }

    /// The sinks where `value` can be read, with the first 160 characters of what was seen there.
    /// The sinks where `value` can be read but those named in `ignoring` (by prefix).
    func leaks(of value: String, ignoring: [String] = []) -> [String] {
        entries.filter { entry in !ignoring.contains { entry.sink.hasPrefix($0) } && ESScan.holds(entry.text, value) }.map { "\($0.sink): \($0.text.prefix(160))" }
    }

    func any(_ sink: String, holds value: String) -> Bool {
        entries.contains { $0.sink.hasPrefix(sink) && ESScan.holds($0.text, value) }
    }
}

/// A field whose session's provider is the Claude API at a host of the case's own; Notion at `NotionAPI.host`; every
/// hand-off, store and log recorded.
final class ESRig {
    static let editor = "com.example.editor"
    static let chatApp = "com.tinyspeck.slackmacgap"
    static let passwordManager = "com.1password.1password"
    static let providerKey = "es-provider-credential"

    let stub = StubHTTP()
    let providerHost = "es-\(UUID().uuidString.prefix(8).lowercased()).example"
    let config: Locked<Config>
    let host: FakeHost
    let clock = ESClock()
    let outside = Locked<[(String, String)]>(initialState: [])
    let secureInput = Locked(initialState: false)
    let window = Locked<FrontContext?>(initialState: nil)
    let learnedFile = TestScratch.temporary("es-learned-\(UUID().uuidString).json")
    private let heard = Locked<[String]>(initialState: [])
    private let stopListening: @Sendable () -> Void

    /// `answer`: what the provider streams back to every request. `autocomplete`: the setting on.
    /// `chineseFirst`: Chinese the main input language, English second (where English words are learned).
    init(words: [String] = [], answer: String = "Fine, thanks.", autocomplete: Bool = false, app: String = ESRig.editor,
         english: Bool = true, chineseFirst: Bool = false) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder(chineseFirst ? [Language.chinese, .english] : [Language.english])
        config.setOrder([OutputLanguage.english, OutputLanguage("fr")])
        config.provider = .anthropic
        config.anthropic = ProviderSettings(model: "es-model", baseURL: "https://\(providerHost)")
        config.redaction = RedactionSettings(enabled: true, customWords: words)
        config.customCommands = [CustomCommand(name: "zebra", type: .prompt, prompt: "Rewrite it more politely.")]
        config.claudeInBackground = false
        config.commandTrigger = "@"
        config.agentPageContext = true
        config.rememberQuestions = true
        config.autocomplete = autocomplete
        config.notes = NoteSettings(destination: .notion,
                                    notion: NotionTarget(id: "01234567-89ab-cdef-0123-456789abcdef", kind: .page, title: "Journal"))
        let box = Locked(initialState: config)
        self.config = box
        stub.register(host: providerHost, StubURLProtocol.Response(
            status: 200, headers: ["Content-Type": "text/event-stream"], chunks: [RedactionTests.claudeAnswer(answer)]))
        stub.register(host: NotionAPI.host, StubURLProtocol.Response(
            status: 200, headers: ["Content-Type": "application/json"],
            chunks: [Data(#"{"object":"page","id":"fedcba98-7654-3210-fedc-ba9876543210","url":"https://www.notion.so/x"}"#.utf8)]))
        let session = stub.session()
        let converter = Converter(
            client: BedrockClient(session: session), loadConfig: { box.withLock { $0 } },
            loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
            loadKey: { _, _ in Self.providerKey }, loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
        var services = SessionServices(converter: converter, loadSettings: { box.withLock { $0 } })
        let (outside, secureInput, window, clock) = (outside, secureInput, window, clock)
        @Sendable func record(_ sink: String, _ text: String) { outside.withLock { $0.append((sink, text)) } }
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.programInstalled = { _ in true }
        services.agentInstalled = { kind, _ in kind == .claude }
        services.englishDictionary = { EnglishDictionary(["hello", "world", "fine"]) }
        services.secureInputActive = { secureInput.withLock { $0 } }
        services.frontContext = { _ in
            guard let context = window.withLock({ $0 }) else { return nil }
            return { context }
        }
        services.page = { _ in nil }
        services.reportTrace = ReportTraceRecorder()
        services.learned = LearnedStore(file: learnedFile, autocomplete: services.autocomplete, temperature: TemperatureSupport(file: nil))
        services.runInTerminal = { args, prompt in record("terminal", (args + [prompt]).joined(separator: "\n")) }
        services.continueInAgent = { args, prompt in record("hand-off", (args + [prompt]).joined(separator: "\n")) }
        services.launchInTerminal = { argv in record("terminal", argv.joined(separator: "\n")) }
        services.startAgent = { prompt in
            record("background agent", prompt)
            return "agent"
        }
        services.continueClaudeSession = { followUp in record("claude session", followUp) }
        services.runProgram = { command, input in
            record("program", command.name + "\n" + input)
            return AsyncThrowingStream { $0.finish() }
        }
        services.addReminder = { draft in record("reminder", String(describing: draft)) }
        services.learnEnglishWord = { record("learned word", $0) }
        services.recordQuestion = { record("remembered question", String(describing: $0)) }
        services.recordOpen = { record("open history", $0) }
        services.saveRecentHandles = { record("recent handles", $0.joined(separator: "\n")) }
        services.noteDestination = { notes in NotionDestination(target: notes.notion, token: "es-notion-token", session: session) }
        let heard = heard
        stopListening = CoreLog.listen { line in heard.withLock { $0.append(line) } }
        self.heard.withLock { _ in }
        host = FakeHost(services: services)
        host.app = app
        host.appTypesKeys = true
        host.focus()
        if english { host.composer.setInputMode(.english) }
    }

    deinit { stopListening() }

    var composer: Composer { host.composer }

    func edit(_ change: (inout Config) -> Void) {
        config.withLock { change(&$0) }
        host.send(.configChanged)
    }

    /// The provider's requests so far.
    var providerRequests: [URLRequest] { stub.requests(host: providerHost) }

    /// How much each sink held at a moment (`mark`): `sinks(after:)` reads only what came after it.
    struct Mark {
        var requests = 0, outside = 0, heard = 0, opened = 0, copied = 0
    }

    func mark() -> Mark {
        Mark(requests: stub.allRequests.count, outside: outside.withLock { $0.count }, heard: heard.withLock { $0.count },
             opened: host.opened.count, copied: host.copied.count)
    }

    /// Everything that left so far, by sink; with `mark`, only what left after it (the trace and the learned file whole).
    func sinks(after mark: Mark = Mark()) -> ESSinks {
        var sinks = ESSinks()
        for request in stub.allRequests.dropFirst(mark.requests) {
            let name = "HTTP \(request.url?.host ?? "?")"
            sinks.add(name + " URL", request.url?.absoluteString ?? "")
            for (field, value) in request.allHTTPHeaderFields ?? [:] { sinks.add(name + " header " + field, value) }
            sinks.add(name + " body", RedactionTests.body(request))
        }
        for (sink, text) in outside.withLock({ $0 }).dropFirst(mark.outside) { sinks.add(sink, text) }
        for item in host.opened.dropFirst(mark.opened) { sinks.add("opened", item) }
        for item in host.copied.dropFirst(mark.copied) { sinks.add("pasteboard", item) }
        for item in host.openedAgents { sinks.add("agent opened", item) }
        for line in heard.withLock({ $0 }).dropFirst(mark.heard) { sinks.add("log", line) }
        let trace = host.session.services.reportTrace.trace.lines(at: clock.now)
        if !trace.isEmpty { sinks.add("report trace", trace.joined(separator: "\n")) }
        if let data = try? Data(contentsOf: learnedFile) { sinks.add("learned file", String(decoding: data, as: UTF8.self)) }
        return sinks
    }

    // MARK: Driving

    /// Whether the session has a request on its way.
    var busy: Bool {
        if case .translating = composer.phase { return true }
        return false
    }

    /// `text` into the draft: typed key by key where it is plain ASCII on one line, else pasted (⌃V), as a user gets a
    /// full-width or multi-line text in.
    func enter(_ text: String) {
        if text.allSatisfy({ $0.isASCII && !$0.isNewline }) {
            host.type(text)
        } else {
            host.clipboard = .text(text)
            host.press(FakeHost.controlV)
            host.settle(timeout: 2) { composer.draft.contains(text.prefix(4)) }
        }
    }

    /// The caret on a line of its own, then "@<command> " picked.
    func pick(_ command: String) {
        if let last = host.document.last, !last.isNewline, host.selection == nil { host.document += "\n" }
        host.type("@" + command)
        host.press(FakeHost.tab)
    }

    /// ⏎, then the session's work handed over until nothing is on its way and `count` more provider requests came, or
    /// `timeout` went by.
    func send(expecting count: Int = 1, timeout: TimeInterval = 5) {
        let before = providerRequests.count
        host.press(FakeHost.enter)
        host.settle(timeout: timeout) { !busy && providerRequests.count >= before + count }
    }

    /// A tap of Shift: Chinese to English (as the Mac tells a modifier change).
    func shiftTap() {
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
    }

    /// The session's work handed over for `seconds`, whatever comes.
    func wait(_ seconds: TimeInterval) { host.settle(timeout: seconds) { false } }

    /// The typing pause of autocomplete over, its read of the field answered and its request answered.
    func pauseEnds() {
        clock.advance(3)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        host.settle(timeout: 5) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
    }
}

/// The session's clock (`SessionServices.uptime`), moved by the test.
final class ESClock: @unchecked Sendable {
    private let time = Locked(initialState: 1000.0)
    var now: TimeInterval { time.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { time.withLock { $0 += seconds } }
}
