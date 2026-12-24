import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct FuzzReviewTests {

    enum Trigger: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case escapedQuote = "an escaped quote"
        case lose = "丢 (U+4E22)"

        var testDescription: String { rawValue }

        var json: String {
            switch self {
            case .escapedQuote: return #"say \""#
            case .lose: return "别丢下"
            }
        }
    }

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

    static func deep(after trigger: Trigger, depth: Int, objects: Bool) -> String {
        let (open, close) = objects ? (#"{"x":"#, "}") : ("[", "]")
        return #"{"a" : ""# + trigger.json + #"", "b" : "# + String(repeating: open, count: depth) + "1"
            + String(repeating: close, count: depth) + "}"
    }

    @Test(arguments: Trigger.allCases, ConfigUTF16Tests.Encoding.allCases)
    func deepUTF16AfterATriggerIsRefused(_ trigger: Trigger, _ encoding: ConfigUTF16Tests.Encoding) {
        let text = Self.deep(after: trigger, depth: OutsideJSON.maximumDepth + 1, objects: false)
        #expect(!OutsideJSON.isShallow(Data(text.utf8)))
        let bytes = encoding.bytes(text)
        #expect(!OutsideJSON.isShallow(bytes), "UTF-16 nested \(OutsideJSON.maximumDepth + 1) deep taken as shallow")
        #expect(throws: (any Error).self) { try OutsideJSON.object(with: bytes) }
    }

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

    @Test func aJoinerSavedAsAWordToHideStillHidesTheEmojiItJoins() throws {
        let settings = RedactionSettings(enabled: true, customWords: ["\u{200D}"])
        let text = "I am 👩‍💻 today"
        #expect(Redaction.find(text, settings: settings) == [Redaction.Found(kind: .item, range: NSRange(location: 5, length: 5))])
        var redaction = try #require(Redaction(settings))
        let hidden = redaction.hide(text)
        #expect(hidden == "I am [ITEM_1] today")
        #expect(redaction.restore(hidden) == text)
    }

    @Test func aJoinerSavedAsAWordToHideHidesEachEmojiOnce() async {
        await #expect(processExitsWith: .success, "a joiner hidden in a family emoji and a single-joiner one") {
            let text = "👨‍👩‍👧‍👦 and 👩‍💻"
            guard var redaction = Redaction(RedactionSettings(enabled: true, customWords: ["\u{200D}"])) else { exit(EXIT_FAILURE) }
            let hidden = redaction.hide(text)
            exit(hidden == "[ITEM_1] and [ITEM_2]" && redaction.restore(hidden) == text ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    static let findings = [Doctor.Finding(area: .languagePacks, status: .problem, title: "The Chinese language pack isn't installed",
                                          fix: .downloadPack(.chinese))]

    @Test func aFixIDOfIntMinIsLeftOut() async {
        await #expect(processExitsWith: .success, "Doctor's answer naming F-9223372036854775808") {
            let answer = DoctorService.parse(#"{"explanation": "Install it.", "fixes": ["F-9223372036854775808", "F1"]}"#,
                                             findings: Self.findings)
            exit(answer == DoctorService.Answer(explanation: "Install it.", fixes: [0], onDevice: false) ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func otherIDsThatNameNoFindingAreLeftOut() {
        let answer = DoctorService.parse(#"{"explanation": "Install it.", "fixes": ["F0", "F-1", "F9223372036854775807", "F1"]}"#,
                                         findings: Self.findings)
        #expect(answer == DoctorService.Answer(explanation: "Install it.", fixes: [0], onDevice: false))
    }

    static func resultLine(usage: String) -> Data {
        Data(#"{"type": "result", "subtype": "success", "is_error": false, "result": "The answer.", "usage": \#(usage)}"#.utf8)
    }

    static let answer = ClaudeSession.Event.result(error: false, interrupted: false, text: "The answer.", status: nil)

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

    @Test func aNegativeTokenCountIsDiscarded() {
        let line = Self.resultLine(usage: #"{"input_tokens": -5, "output_tokens": 10}"#)
        #expect(ClaudeSession.usage(line) == nil)
        #expect(ClaudeStreamDriver().received(line).events == [Self.answer])
    }

    @Test func claudeUsageThatFitsIsSummed() {
        let line = Self.resultLine(usage: #"{"input_tokens": 10, "cache_creation_input_tokens": 2, "cache_read_input_tokens": 3, "output_tokens": 5}"#)
        #expect(ClaudeSession.usage(line) == 20)
        #expect(ClaudeStreamDriver().received(line).events == [.usage(20), Self.answer])
    }

    @Test func acpUsageThatOverflowsIsDiscarded() async {
        await #expect(processExitsWith: .success, "an ACP prompt response with inputTokens Int.max and outputTokens 1") {
            let result = (try? OutsideJSON.object(with: Data(#"{"usage": {"inputTokens": 9223372036854775807, "outputTokens": 1}}"#.utf8)))
                as? [String: Any]
            exit(ACPDriver.usage(result) == nil ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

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
