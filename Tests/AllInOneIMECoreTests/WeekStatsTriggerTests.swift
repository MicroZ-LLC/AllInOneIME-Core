import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct WeekStatsTriggerTests {
    static func snapshot(own: Bool = true) -> WeekStats.Snapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        calendar.firstWeekday = 2
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12)) ?? Date()
        let stats = WeekStats(now: { now }, calendar: calendar, salt: Data(repeating: 0xA7, count: 32))
        for _ in 0..<3 { stats.recordCommand(id: "question", source: .builtIn, bundleID: "com.example.editor", usedAI: true) }
        for _ in 0..<2 { stats.recordCommand(id: "reply", source: .builtIn, bundleID: "com.example.chat", usedAI: true) }
        if own { stats.recordCommand(id: "sig", source: .own, bundleID: "com.example.editor", usedAI: false) }
        return stats.snapshot(for: .current)
    }

    func with<T>(_ trigger: String, _ body: () throws -> T) rethrows -> T {
        try UIText.$scopedCommandTrigger.withValue(trigger, operation: body)
    }

    @Test(arguments: ["en", "zh-Hans"])
    func commandNamesUseTheTrigger(_ language: String) {
        with("~") {
            let names = Self.snapshot().shareCommands(hideOwnCommandNames: false, language: language).map(\.displayName)
            #expect(names.contains("~question") && names.contains("~reply") && names.contains("~sig"), "\(names)")
            #expect(names.allSatisfy { !$0.contains("@") }, "no @ with the trigger ~: \(names)")
        }
    }

    @Test func storedIdsAndHiddenNamesStayAsTheyAre() {
        with("~") {
            let shown = Self.snapshot().shareCommands(hideOwnCommandNames: true, language: "en")
            #expect(Set(shown.map(\.id)) == ["question", "reply", "sig"], "ids unchanged: \(shown.map(\.id))")
            let own = shown.first { $0.source == .own }
            #expect(own?.isHidden == true && own?.displayName == "My command 1", "\(String(describing: own))")
        }
    }

    @Test(arguments: ["en", "zh-Hans"])
    func hideNamesExampleUsesTheTrigger(_ language: String) {
        with("~") {
            let note = WeekStatsText(Self.snapshot(), language: language).hideNamesNote
            #expect(note.contains("~sig") && !note.contains("@"), "\(note)")
        }
    }

    @Test(arguments: ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "pt-BR"])
    func hintUsesTheTrigger(_ language: String) throws {
        try with("~") {
            let hint = try #require(WeekStatsText(Self.snapshot(own: false), language: language).commandHint,
                                    "the premise: every command listed, the hint shown")
            #expect(hint.contains("~") && !hint.contains("@"), "\(language): \(hint)")
        }
    }

    @Test func spokenCardUsesTheTrigger() {
        with("~") {
            let text = WeekStatsText(Self.snapshot(), language: "en")
            for spoken in [text.spoken(), text.spoken(forShare: true)] {
                #expect(spoken.contains("~question") && !spoken.contains("@"), "\(spoken)")
            }
        }
    }

    @Test func theDefaultTriggerStillSaysAt() {
        with("@") {
            let snapshot = Self.snapshot()
            let names = snapshot.shareCommands(hideOwnCommandNames: false, language: "en").map(\.displayName)
            #expect(names.contains("@question") && names.contains("@sig"), "\(names)")
            #expect(WeekStatsText(snapshot, language: "en").hideNamesNote.contains("@sig"))
            let hint = WeekStatsText(Self.snapshot(own: false), language: "en").commandHint
            #expect(hint == "Type @ at the start of a line to see every command", "\(String(describing: hint))")
        }
    }
}
