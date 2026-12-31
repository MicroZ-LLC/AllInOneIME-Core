import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct OutOfRangeDataTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func usage(version: Int = 2, day content: String) -> Data {
        let day = WeekStats.key(now, calendar: WeekStats.defaultCalendar())
        return Data(#"{"version":\#(version),"days":{"\#(day)":\#(content)}}"#.utf8)
    }

    static let hugeUsage: [String: Data] = [
        "own commands": usage(day: """
            {"commands":{"own":{"first":{"runs":\(Int.max),"ai":\(Int.max)},"second":{"runs":\(Int.max),"ai":\(Int.max)}}}}
            """),
        "renamed commands": usage(day: """
            {"commands":{"own":{"first":{"runs":\(Int.max),"ai":1}}},"earlier":{"own":{"runs":\(Int.max),"ai":\(Int.max)}}}
            """),
        "version 1": usage(version: 1, day: """
            {"commands":{"first":{"source":"own","runs":\(Int.max),"ai":\(Int.max)},"second":{"source":"own","runs":\(Int.max),"ai":\(Int.max)}}}
            """),
        "clipboard pastes": usage(day: #"{"clipboardPastes":\#(Int.max)}"#),
        "below zero": usage(day: """
            {"commands":{"own":{"first":{"runs":\(Int.min),"ai":\(Int.min)},"second":{"runs":\(Int.min),"ai":\(Int.min)}}}}
            """),
    ]

    @Test(arguments: hugeUsage.keys.sorted())
    func aUsageFileWithHugeCountsDoesntEndTheInputMethodAtLaunch(_ name: String) async {
        await #expect(processExitsWith: .success, "\(name)") { [name] in
            let stats = WeekStats(now: { Self.now })
            try stats.restore(from: #require(Self.hugeUsage[name]))
            _ = stats.snapshot(for: .current)
            stats.keepCommands([], from: .own)
            stats.recordCommand(id: "first", source: .own, bundleID: nil, usedAI: true)
            stats.recordClipboardPaste()
            _ = (stats.hasCommands, stats.snapshot(for: .current), stats.snapshot(for: .previous))
            _ = try stats.serializedData()
            exit(EXIT_SUCCESS)
        }
    }

    @Test(arguments: ["1e20", "1e308"])
    func aCommandsHugeTimeoutCanBeShownInItsEditor(_ seconds: String) async {
        await #expect(processExitsWith: .success, "timeoutSeconds \(seconds)") { [seconds] in
            let json = #"{"customCommands":[{"name":"x","type":"run","argv":["echo"],"timeoutSeconds":\#(seconds)}]}"#
            let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
            let command = try #require(config.customCommands.first)
            exit(Int(command.timeout) > 0 ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }

    @Test func aClipboardItemCopiedFarInThePastHasAnAge() async {
        await #expect(processExitsWith: .success) {
            let copied = Date(timeIntervalSinceReferenceDate: -1e30)
            _ = RelativeTime.ago(copied, now: Self.now, language: "en", style: .short)
            exit(EXIT_SUCCESS)
        }
    }

    @Test func aHindiPackWithAVowelOfOneFormIsRefusedInsteadOfEndingTheInputMethod() async {
        await #expect(processExitsWith: .success) {
            let folder = TestScratch.temporary("hindi-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let json = #"{"consonants":{"k":"क"},"vowels":{"a":["अ"]},"anusvara":{},"virama":"्","danda":"।","endings":{},"words":{}}"#
            try Data(json.utf8).write(to: folder.appendingPathComponent(HindiTables.fileName))
            guard let tables = try? HindiTables.load(from: folder) else { exit(EXIT_SUCCESS) }
            _ = HindiTransliteration(tables: tables).candidates("ka")
            exit(EXIT_FAILURE)
        }
    }

    @Test func aHangulPackWithTooManyInitialsIsRefusedInsteadOfEndingTheInputMethod() async {
        await #expect(processExitsWith: .success) {
            let folder = TestScratch.temporary("hangul-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let initials = String(repeating: "ㄱ", count: 20) + "ㅎ"
            let json = #"{"keys":{},"shiftKeys":{},"initials":"\#(initials)","medials":"ㅏ","finals":"","compoundVowels":{},"compoundFinals":{}}"#
            try Data(json.utf8).write(to: folder.appendingPathComponent(HangulTables.fileName))
            guard let tables = try? HangulTables.load(from: folder) else { exit(EXIT_SUCCESS) }
            var composer = HangulComposer(tables: tables)
            _ = composer.feed("ㅎ") + composer.feed("ㅏ")
            _ = composer.preedit
            exit(EXIT_FAILURE)
        }
    }

    @Test func hugeTokenCountsFromAnAIServiceDontEndTheInputMethod() async {
        await #expect(processExitsWith: .success) {
            var services = SessionServices(converter: Converter(), loadSettings: { .default })
            services.autocomplete = AutocompleteStore()
            let host = FakeHost(services: services)
            for request in 1...2 {
                (host.session.autocomplete.asked, host.session.autocomplete.pause) = (request, request)
                let answer = Autocomplete.Answer(text: nil, before: "", route: .cloud(.anthropic), inputTokens: Int.max, outputTokens: Int.max)
                host.session.autocompleteAnswered(.success(answer), request: request)
            }
            exit(services.autocomplete.metrics.cloudInputTokens == Int.max ? EXIT_SUCCESS : EXIT_FAILURE)
        }
    }
}
