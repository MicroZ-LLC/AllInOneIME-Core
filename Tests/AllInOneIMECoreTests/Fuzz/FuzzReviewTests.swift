import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The review of the decoder fuzz fixes (PR #21 at 38ba9c4): each finding as the smallest input that shows it, written
// by the test author for the implementer (AGENTS.md rules 11, 19 and 20). They fail today. A trap runs in a child
// process (an exit test, as FuzzRegressionTests' do): it fails its test, not the run. Each test with a file has a
// folder of its own in the temporary folder.

struct FuzzReviewTests {
    // MARK: - R1. The depth check reads UTF-16 as bytes

    /// What, inside a string of a UTF-16 text, the byte-wise depth check (`OutsideJSON.isShallow`, OutsideJSON.swift:36)
    /// reads as the string's end: from there on, what is in a string is read as syntax, and syntax as in a string.
    enum Trigger: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// An escaped quote: the NUL byte after the backslash (LE: 5C 00 22 00; BE: 00 5C 00 22) takes the escape.
        case escapedQuote = "an escaped quote"
        /// 丢 (U+4E22, "lose"), a common Chinese character: one of its two bytes is 22, a quote, in either order (LE:
        /// 22 4E; BE: 4E 22). So no fix that only passes over the NUL bytes is enough.
        case lose = "丢 (U+4E22)"

        var testDescription: String { rawValue }

        /// The string's content in JSON.
        var json: String {
            switch self {
            case .escapedQuote: return #"say \""#
            case .lose: return "别丢下"
            }
        }
    }

    /// A config file a user saved as UTF-16 (Notepad's "UTF-16 LE"), shallow: one string holds `trigger`, another 64
    /// opening brackets (a pattern, a prompt's example). `uiLanguage` is set, so Settings' first look reads it too.
    static func bracketsText(_ trigger: Trigger) -> String {
        [
            "{",
            #"  "typeOut" : false,"#,
            #"  "uiLanguage" : "zh-Hans","#,
            #"  "futureNote" : ""# + trigger.json + #"","#,
            #"  "futurePattern" : ""# + String(repeating: "[", count: 64) + #"","#,
            #"  "maxTokens": 4000"#,
            "}",
            "",
        ].joined(separator: "\r\n")
    }

    /// R1. That file in each of the ways the loader reads UTF-16: the depth check (`OutsideJSON.isShallow`) passes it,
    /// it loads as the same text saved as UTF-8 does, Settings' first look finds its language, a change from the menu
    /// is written in place (as UTF-8, as ConfigUTF16Tests says), and Settings opens it and saves. (Fails today: the
    /// check takes `trigger` for the end of its string and the 64 brackets for nesting, and refuses the file as too
    /// deep, so the load throws, `uiLanguage` is nil, the change throws and Settings can't save.)
    @Test(arguments: Trigger.allCases, ConfigUTF16Tests.Encoding.allCases)
    func aShallowUTF16ConfigIsReadAndSaved(_ trigger: Trigger, _ encoding: ConfigUTF16Tests.Encoding) throws {
        let text = Self.bracketsText(trigger)
        let bytes = encoding.bytes(text)
        #expect(OutsideJSON.isShallow(bytes), "a shallow UTF-16 config refused as too deep")
        let url = try Self.file(bytes)
        let loaded = try? Config.load(from: url)
        #expect(loaded != nil, "the config doesn't load")
        #expect(try loaded == Config.load(from: Self.file(Data(text.utf8))))
        #expect(ConfigFile.uiLanguage(from: url) == "zh-Hans")

        let store = SettingsStore(configURL: url)
        #expect(store.loadError == nil && store.canSave, "\(store.loadError ?? "")")

        #expect((try? Config.change(at: url) { $0.typeOut = true }) != nil, "the menu's change throws")
        let typingOut = text.replacingOccurrences(of: #""typeOut" : false"#, with: #""typeOut" : true"#)
        let written = try Data(contentsOf: url)
        #expect(written == Data(typingOut.utf8), "\(String(decoding: written, as: UTF8.self).debugDescription)")
    }

    /// The control (passes today): the same text saved as UTF-8 is shallow, loads and is changed in place.
    @Test(arguments: Trigger.allCases)
    func theSameConfigInUTF8IsReadAndSaved(_ trigger: Trigger) throws {
        let data = Data(Self.bracketsText(trigger).utf8)
        #expect(OutsideJSON.isShallow(data))
        let url = try Self.file(data)
        #expect(try !Config.load(from: url).typeOut)
        #expect(ConfigFile.uiLanguage(from: url) == "zh-Hans")
        try Config.change(at: url) { $0.typeOut = true }
        #expect(try Config.load(from: url).typeOut)
    }

    /// `{"a" : "<trigger>", "b" : …}` with `b` nested `depth` deep (arrays, or objects `{"x":`), as text.
    static func deep(after trigger: Trigger, depth: Int, objects: Bool) -> String {
        let (open, close) = objects ? (#"{"x":"#, "}") : ("[", "]")
        return #"{"a" : ""# + trigger.json + #"", "b" : "# + String(repeating: open, count: depth) + "1"
            + String(repeating: close, count: depth) + "}"
    }

    /// R1, the other way: the same misreading hides real nesting. UTF-16 nested 65 deep after a string that holds
    /// `trigger` is refused, in each byte order, as the same text in UTF-8 is. (Fails today: `isShallow` is true, so
    /// `OutsideJSON.object` parses it: after the misread end of the string every bracket is taken as inside one, at
    /// any depth.)
    @Test(arguments: Trigger.allCases, ConfigUTF16Tests.Encoding.allCases)
    func deepUTF16AfterATriggerIsRefused(_ trigger: Trigger, _ encoding: ConfigUTF16Tests.Encoding) {
        let text = Self.deep(after: trigger, depth: OutsideJSON.maximumDepth + 1, objects: false)
        #expect(!OutsideJSON.isShallow(Data(text.utf8)))  // the control (passes today)
        let bytes = encoding.bytes(text)
        #expect(!OutsideJSON.isShallow(bytes), "UTF-16 nested \(OutsideJSON.maximumDepth + 1) deep taken as shallow")
        #expect(throws: (any Error).self) { try OutsideJSON.object(with: bytes) }
    }

    /// R1, what the hidden nesting does: a config.json in UTF-16 LE with objects nested 600 deep after that string, read
    /// by Settings' first look (`ConfigFile.uiLanguage`) and by Doctor on a thread with a worker's stack (512 KB): read
    /// or refused, no trap. (Fails today on macOS: the check lets it through, and the child dies of a stack overflow,
    /// SIGBUS, in `JSONSerialization` as in FuzzRegressionTests F1. Passes on Linux, whose `JSONSerialization` stops
    /// at its own depth limit first.)
    @Test(arguments: ["uiLanguage", "doctor"])
    func deepUTF16AfterAnEscapedQuoteDoesntOverflowAWorkersStack(_ reader: String) async {
        await #expect(processExitsWith: .success, "\(reader) of UTF-16 objects nested 600 deep after an escaped quote") { [reader] in
            let data = ConfigUTF16Tests.Encoding.littleEndianWithBOM.bytes(Self.deep(after: .escapedQuote, depth: 600, objects: true))
            let url = try Self.file(data)
            onAWorkerSizedStack {
                if reader == "uiLanguage" {
                    _ = ConfigFile.uiLanguage(from: url)
                } else {
                    _ = Doctor.configFindings(data: data, error: nil, config: .default, language: "en")
                }
            }
            exit(EXIT_SUCCESS)
        }
    }

    static func file(_ data: Data) throws -> URL {
        let folder = TestScratch.temporary("fuzz-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try data.write(to: url)
        return url
    }

    // MARK: - R2. A saved zero-width joiner rule no longer hides anything

    /// R2. A zero-width joiner saved in Words to hide (config.json's `redaction.customWords`), in a text with an emoji of
    /// one joiner (👩‍💻): the emoji is hidden whole, as one placeholder, and put back. (Fails today: nothing is found
    /// and the emoji goes to the provider as typed. Before 54ef9e4 the joiner matched and `Folded.original` widened the
    /// match to the whole Character; the new guard in `Redaction.wordRegex`, Redaction.swift:439, drops any word made
    /// only of default-ignorable characters, while Settings still lists the rule.)
    @Test func aJoinerSavedAsAWordToHideStillHidesTheEmojiItJoins() throws {
        let settings = RedactionSettings(enabled: true, customWords: ["\u{200D}"])
        let text = "I am 👩‍💻 today"
        #expect(Redaction.find(text, settings: settings) == [Redaction.Found(kind: .item, range: NSRange(location: 5, length: 5))])
        var redaction = try #require(Redaction(settings))
        let hidden = redaction.hide(text)
        #expect(hidden == "I am [ITEM_1] today")
        #expect(redaction.restore(hidden) == text)
    }

    /// R2 with emoji of several joiners (a family's three): each emoji is one placeholder (its joiners' matches merged,
    /// `Redaction.merged`), and all of it comes back. (Fails today: nothing is hidden. In a child process: replacing
    /// overlapping ranges is FuzzRegressionTests F3's trap.)
    @Test func aJoinerSavedAsAWordToHideHidesEachEmojiOnce() async {
        await #expect(processExitsWith: .success, "a joiner hidden in a family emoji and a single-joiner one") {
            let text = "👨‍👩‍👧‍👦 and 👩‍💻"
            guard var redaction = Redaction(RedactionSettings(enabled: true, customWords: ["\u{200D}"])) else { exit(EXIT_FAILURE) }
            let hidden = redaction.hide(text)
            exit(hidden == "[ITEM_1] and [ITEM_2]" && redaction.restore(hidden) == text ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    // MARK: - R3. Doctor's fix ID of Int.min

    /// One finding with a fix: the model may name it as "F1".
    static let findings = [Doctor.Finding(area: .languagePacks, status: .problem, title: "The Chinese language pack isn't installed",
                                          fix: .downloadPack(.chinese))]

    /// R3. The model's explanation (the provider's text, `DoctorService.parse`) naming the fix "F-9223372036854775808"
    /// and the real one: the explanation and the real fix, the other left out, no trap. (Fails today: the child dies of
    /// an arithmetic overflow: `Int("-9223372036854775808")` is Int.min and `n - 1`, DoctorService.swift:105, traps
    /// before `findings.indices.contains` is asked.)
    @Test func aFixIDOfIntMinIsLeftOut() async {
        await #expect(processExitsWith: .success, "Doctor's answer naming F-9223372036854775808") {
            let answer = DoctorService.parse(#"{"explanation": "Install it.", "fixes": ["F-9223372036854775808", "F1"]}"#,
                                             findings: Self.findings)
            exit(answer == DoctorService.Answer(explanation: "Install it.", fixes: [0], onDevice: false) ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    /// The control (passes today): other IDs that name no finding are left out.
    @Test func otherIDsThatNameNoFindingAreLeftOut() {
        let answer = DoctorService.parse(#"{"explanation": "Install it.", "fixes": ["F0", "F-1", "F9223372036854775807", "F1"]}"#,
                                         findings: Self.findings)
        #expect(answer == DoctorService.Answer(explanation: "Install it.", fixes: [0], onDevice: false))
    }

    // MARK: - R4. Token counts that overflow when summed

    /// A Claude Code `result` line with the answer and `usage`.
    static func resultLine(usage: String) -> Data {
        Data(#"{"type": "result", "subtype": "success", "is_error": false, "result": "The answer.", "usage": \#(usage)}"#.utf8)
    }

    static let answer = ClaudeSession.Event.result(error: false, interrupted: false, text: "The answer.", status: nil)

    /// R4. A `result` line whose token counts don't fit in an Int when summed: its usage is discarded
    /// (`ClaudeSession.usage` nil), and the session still gets the answer (`ClaudeStreamDriver.received`: the result,
    /// no usage). (Fails today: the child dies of an arithmetic overflow in `counts.reduce(0, +)`,
    /// ClaudeSession.swift:401.)
    @Test(arguments: [
        #"{"input_tokens": 9223372036854775807, "output_tokens": 1}"#,
        #"{"input_tokens": -9223372036854775808, "output_tokens": -1}"#,
        #"{"input_tokens": 4611686018427387904, "cache_creation_input_tokens": 4611686018427387904, "output_tokens": 0}"#,
    ])
    func claudeUsageThatOverflowsIsDiscardedAndTheAnswerKept(_ usage: String) async {
        await #expect(processExitsWith: .success, "a result line with usage \(usage)") { [usage] in
            let line = Self.resultLine(usage: usage)
            guard ClaudeSession.usage(line) == nil else { exit(EXIT_FAILURE) }
            exit(ClaudeStreamDriver().received(line).events == [Self.answer] ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    /// R4, "validate each count": a negative count is malformed too, and discarded, the answer kept. (Fails today: the
    /// sum is taken as it is, 5 here.)
    @Test func aNegativeTokenCountIsDiscarded() {
        let line = Self.resultLine(usage: #"{"input_tokens": -5, "output_tokens": 10}"#)
        #expect(ClaudeSession.usage(line) == nil)
        #expect(ClaudeStreamDriver().received(line).events == [Self.answer])
    }

    /// The control (passes today): counts that fit are summed, and come before the answer.
    @Test func claudeUsageThatFitsIsSummed() {
        let line = Self.resultLine(usage: #"{"input_tokens": 10, "cache_creation_input_tokens": 2, "cache_read_input_tokens": 3, "output_tokens": 5}"#)
        #expect(ClaudeSession.usage(line) == 20)
        #expect(ClaudeStreamDriver().received(line).events == [.usage(20), Self.answer])
    }

    // MARK: - R4's siblings: the same sums in the ACP and Codex drivers (beyond the review)

    /// An ACP agent's prompt response whose `inputTokens` and `outputTokens` overflow when summed: no usage, no trap.
    /// (Fails today: the child dies of an arithmetic overflow in `counts.reduce(0, +)` of `ACPDriver.usage`,
    /// ACPSession.swift:382, the same code as R4's.)
    @Test func acpUsageThatOverflowsIsDiscarded() async {
        await #expect(processExitsWith: .success, "an ACP prompt response with inputTokens Int.max and outputTokens 1") {
            let result = (try? OutsideJSON.object(with: Data(#"{"usage": {"inputTokens": 9223372036854775807, "outputTokens": 1}}"#.utf8)))
                as? [String: Any]
            exit(ACPDriver.usage(result) == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    /// Codex's `thread/tokenUsage/updated` during a turn, with a total and a last count whose difference doesn't fit in
    /// an Int: no usage event, no trap. (Fails today: the child dies of an arithmetic overflow, `total - last` in
    /// `CodexDriver.notification`, CodexSession.swift:252-253.)
    @Test(arguments: [[Int.min, 1], [Int.max, -1]])
    func codexUsageThatOverflowsIsDiscarded(_ counts: [Int]) async {
        await #expect(processExitsWith: .success, "Codex's token usage with total \(counts[0]) and last \(counts[1])") { [counts] in
            func line(_ object: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: object)) ?? Data() }
            let driver = CodexDriver(directory: FileManager.default.temporaryDirectory, threadID: nil)
            _ = driver.opening()
            _ = driver.message("q", images: [])
            _ = driver.received(line(["id": 1, "result": [String: Any]()]))
            _ = driver.received(line(["id": 2, "result": ["config": [String: Any]()]]))
            _ = driver.received(line(["id": 3, "result": ["thread": ["id": "t1"]]]))
            let events = driver.received(line(["method": "thread/tokenUsage/updated", "params": [
                "threadId": "t1", "turnId": "turn_1",
                "tokenUsage": ["total": ["totalTokens": counts[0]], "last": ["totalTokens": counts[1]]],
            ]])).events
            exit(events.contains { if case .usage = $0 { true } else { false } } ? EXIT_FAILURE : EXIT_SUCCESS)
        }
    }

    /// The control (passes today): Codex's usage that fits is the turn's.
    @Test func codexUsageThatFitsIsTheTurns() {
        func line(_ object: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: object)) ?? Data() }
        let driver = CodexDriver(directory: FileManager.default.temporaryDirectory, threadID: nil)
        _ = driver.opening()
        _ = driver.message("q", images: [])
        _ = driver.received(line(["id": 1, "result": [String: Any]()]))
        _ = driver.received(line(["id": 2, "result": ["config": [String: Any]()]]))
        _ = driver.received(line(["id": 3, "result": ["thread": ["id": "t1"]]]))
        let events = driver.received(line(["method": "thread/tokenUsage/updated", "params": [
            "threadId": "t1", "turnId": "turn_1", "tokenUsage": ["total": ["totalTokens": 1500], "last": ["totalTokens": 500]],
        ]])).events
        #expect(events == [.usage(500)])
    }
}
