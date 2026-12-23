import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct MixedEdgeCase: Sendable, CustomTestStringConvertible {
    var before: String?
    var afterEnglishPick = false
    var picked: String
    var testDescription: String { "\(before.map { "「\($0)」" } ?? "unknown") \(afterEnglishPick ? "after English, " : "")+ \(picked)" }
}

@Suite("Spaces between Chinese and English: the rule")
struct MixedSpacingRuleAcceptanceTests {
    static let edges: [MixedEdgeCase] = [
        .init(before: "我们用", picked: "Bedrock"),
        .init(before: "我们用 Bedrock", afterEnglishPick: true, picked: "的"),
        .init(before: "我们用", picked: "Bedrock，"),
        .init(before: nil, afterEnglishPick: true, picked: "的"),
        .init(before: "看 https://a.com 然后用", picked: "Bedrock"),
        .init(before: "问 @小王 了，我们用", picked: "Bedrock"),
        .init(before: "我们", picked: "iPhone 15"),
    ]

    static let notEdges: [MixedEdgeCase] = [
        .init(before: "我们用 Bedrock", afterEnglishPick: true, picked: "，"),
        .init(before: "我们用 Bedrock", afterEnglishPick: true, picked: "。"),
        .init(before: "我们用 Bedrock", afterEnglishPick: true, picked: "SDK"),
        .init(before: "我们用 Bedrock ", afterEnglishPick: true, picked: "的"),
        .init(before: "", picked: "Bedrock"),
        .init(before: "第一行\n", picked: "Bedrock"),
        .init(before: "我们用 ", picked: "Bedrock"),
        .init(before: "我们用\u{3000}", picked: "Bedrock"),
        .init(before: "你好，", picked: "Bedrock"),
        .init(before: "（", picked: "Bedrock"),
        .init(before: "他说“", picked: "Bedrock"),
        .init(before: "完了。", picked: "Bedrock"),
        .init(before: "如下：", picked: "Bedrock"),
        .init(before: "use", picked: "Bedrock"),
        .init(before: "@小王", picked: "Bedrock"),
        .init(before: "发给 @小王", picked: "Bedrock"),
        .init(before: "https://a.com/文档", picked: "API"),
        .init(before: "见 www.example.com/页面", picked: "API"),
        .init(before: "/usr/local/目录", picked: "API"),
        .init(before: "~/目录", picked: "API"),
        .init(before: "if (a[0] > 1) { b(); } // 注", picked: "API"),
        .init(before: "我买了3", picked: "个"),
        .init(before: "我们用vim", picked: "的"),
        .init(before: "我们用 Bedrock", picked: "的"),
        .init(before: nil, picked: "Bedrock"),
        .init(before: nil, picked: "的"),
        .init(before: "我们", picked: "用"),
        .init(before: "买了件", picked: "T恤"),
        .init(before: "炒", picked: "A股"),
        .init(before: "唱", picked: "卡拉OK"),
        .init(before: "选项", picked: "A"),
        .init(before: "会写", picked: "C++"),
        .init(before: "今年是", picked: "2026"),
        .init(before: "买了", picked: "3个"),
    ]

    @Test(arguments: edges)
    func chineseMeetingAnEnglishCandidateIsAnEdge(_ c: MixedEdgeCase) {
        #expect(MixedSpacing.isEdge(before: c.before, afterEnglishPick: c.afterEnglishPick, picked: c.picked))
    }

    @Test(arguments: notEdges)
    func everythingElseIsNot(_ c: MixedEdgeCase) {
        #expect(!MixedSpacing.isEdge(before: c.before, afterEnglishPick: c.afterEnglishPick, picked: c.picked))
    }

    @Test(arguments: ["Bedrock", "iPhone 15", "GPT4", "OK", "API"])
    func anEnglishCandidate(_ text: String) {
        #expect(MixedSpacing.isEnglishCandidate(text))
    }

    @Test(arguments: ["A", "C++", "3个", "T恤", "2026", "", " ", "的", "卡拉OK", "A股", "3D", "Yahoo!", "，", "café 吧"])
    func notAnEnglishCandidate(_ text: String) {
        #expect(!MixedSpacing.isEnglishCandidate(text))
    }

    private func joined(_ pieces: [String], after: String? = "") -> String {
        MixedSpacing.joined(pieces.map { MixedSpacing.Piece($0) }, after: after)
    }

    @Test func aSentenceAsItWouldBePicked() {
        #expect(joined(["我们用", "Bedrock", "的"]) == "我们用 Bedrock 的")
        #expect(joined(["Bedrock", "的"]) == "Bedrock 的")
        #expect(joined(["Bedrock", "的"], after: nil) == "Bedrock 的")
        #expect(joined(["我们用", "Bedrock，", "很好"]) == "我们用 Bedrock，很好")
        #expect(MixedSpacing.joined([.init("我们用"), .init("vim", picked: false), .init("的")]) == "我们用vim的")
        #expect(joined([]) == "")
    }

    @Test(arguments: ["", nil] as [String?])
    func joinedNeverDoublesASpaceStartsWithOneOrPutsOneBesidePunctuation(_ start: String?) {
        let words = ["我们", "Bedrock", "的", "，", "。", "（", "）", "Swift，"]
        for a in words {
            for b in words {
                for c in words {
                    let out = joined([a, b, c], after: start)
                    #expect(out.filter { $0 != " " } == a + b + c, "\(a)|\(b)|\(c)")
                    #expect(!out.contains("  ") && !out.hasPrefix(" "), "「\(out)」")
                    for mark in ["，", "。", "（", "）"] {
                        #expect(!out.contains(" " + mark) && !out.contains(mark + " "), "「\(out)」")
                    }
                }
            }
        }
    }

    @Test func aSpaceTheUserTypedIsNotDoubled() {
        let typed = MixedSpacing.Piece(" ", picked: false)
        #expect(MixedSpacing.joined([.init("我们用"), typed, .init("Bedrock"), typed, .init("的")]) == "我们用 Bedrock 的")
    }

    @Test func theHundredSentences() throws {
        let url = try #require(Bundle.module.url(forResource: "mixed-sentences", withExtension: "tsv", subdirectory: "Fixtures"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 100)
        func spaces(_ text: String) -> Set<Int> {
            var letters = 0, found: Set<Int> = []
            for character in text {
                if character == " " { found.insert(letters) } else { letters += 1 }
            }
            return found
        }
        var missing: [String] = []
        for line in lines {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            try #require(fields.count == 4, "\(line)")
            let pieces = fields[2].split(separator: "|").map {
                $0.hasPrefix("~") && $0.count > 1 && !$0.hasPrefix("~/")
                    ? MixedSpacing.Piece(String($0.dropFirst()), picked: false)
                    : MixedSpacing.Piece(String($0), picked: !$0.hasPrefix("~/"))
            }
            let wanted = fields[3], got = MixedSpacing.joined(pieces)
            guard got.filter({ $0 != " " }) == wanted.filter({ $0 != " " }) else {
                Issue.record("text changed: \(wanted) became 「\(got)」")
                continue
            }
            #expect(spaces(got).isSubset(of: spaces(wanted)), "a space where none is wanted: 「\(got)」, wanted 「\(wanted)」")
            if !spaces(wanted).isSubset(of: spaces(got)) { missing.append(wanted) }
        }
        #expect(missing.count <= 3, "\(missing.count) without their spaces: \(missing)")
    }
}

@Suite("Spaces between Chinese and English: the habit")
struct MixedSpacingHabitAcceptanceTests {
    @Test func threeTypedSpacesInARowStartIt() {
        var habit = MixedSpacingHabit()
        #expect(!habit.on)
        #expect(habit.edge(spacedByUser: true) == nil && habit.edge(spacedByUser: true) == nil && !habit.on)
        #expect(habit.edge(spacedByUser: true) == .started && habit.on)
        #expect(habit.edge(spacedByUser: true) == nil && habit.on, "said once")
    }

    @Test func anEdgeWithoutASpaceStartsTheCountAgain() {
        var habit = MixedSpacingHabit()
        for spaced in [true, true, false, true, true] { #expect(habit.edge(spacedByUser: spaced) == nil) }
        #expect(!habit.on)
        #expect(habit.edge(spacedByUser: true) == .started)
    }

    private func started() -> MixedSpacingHabit {
        var habit = MixedSpacingHabit()
        for _ in 0..<3 { _ = habit.edge(spacedByUser: true) }
        return habit
    }

    @Test func twoRefusalsInARowStopIt() {
        var habit = started()
        #expect(habit.on)
        #expect(habit.refused() == nil && habit.on)
        #expect(habit.refused() == .stopped && !habit.on)
        #expect(habit.refused() == nil, "said once")
    }

    @Test func aKeptSpaceClearsTheRefusals() {
        var habit = started()
        #expect(habit.refused() == nil)
        habit.kept()
        #expect(habit.refused() == nil && habit.on)
    }

    @Test func afterStoppingThreeTypedSpacesStartItAgain() {
        var habit = started()
        _ = habit.refused()
        _ = habit.refused()
        #expect(habit.edge(spacedByUser: true) == nil && habit.edge(spacedByUser: true) == nil && !habit.on)
        #expect(habit.edge(spacedByUser: true) == .started && habit.on)
    }

    @Test func theHabitSurvivesCoding() throws {
        let habit = started()
        let read = try JSONDecoder().decode(MixedSpacingHabit.self, from: JSONEncoder().encode(habit))
        #expect(read == habit && read.on)
    }

    @Test func theTrackerRemembersAnEnglishPickUntilTheCaretMoves() {
        var tracker = MixedSpacingTracker()
        #expect(!tracker.afterEnglishPick && !tracker.refusedHere)
        _ = tracker.put("Bedrock", picked: true, spaceAdded: false, before: "我们用")
        #expect(tracker.afterEnglishPick)
        tracker.moved()
        #expect(!tracker.afterEnglishPick && !tracker.refusedHere)
        _ = tracker.put("vim", picked: false, spaceAdded: false, before: "我们用")
        #expect(!tracker.afterEnglishPick, "letters put in raw are not a pick")
        _ = tracker.put("的", picked: true, spaceAdded: false, before: "我们用vim")
        #expect(!tracker.afterEnglishPick)
    }

    private func store(_ file: URL? = nil) -> LearnedStore {
        LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    }

    private func on(_ store: LearnedStore) {
        for _ in 0..<3 { store.mixedSpacing(.spacedByUser) }
    }

    private let row = ["中英文之间自动加空格", "Spaces between Chinese and English"]

    private func rows(_ store: LearnedStore) -> [LearnedItem] {
        store.items(appName: { _ in nil }).filter { row.contains($0.text) }
    }

    @Test func theStoreStartsAndStopsTheHabit() {
        let learned = store()
        #expect(!learned.spacesMixedText && rows(learned).isEmpty)
        #expect(learned.mixedSpacing(.spacedByUser) == nil && learned.mixedSpacing(.spacedByUser) == nil)
        #expect(learned.mixedSpacing(.spacedByUser) == .started && learned.spacesMixedText)
        #expect(rows(learned).count == 1)
        #expect(learned.mixedSpacing(.refused) == nil && learned.mixedSpacing(.kept) == nil && learned.mixedSpacing(.refused) == nil)
        #expect(learned.spacesMixedText)
        #expect(learned.mixedSpacing(.refused) == .stopped && !learned.spacesMixedText)
        #expect(rows(learned).isEmpty, "listed only while it is on")
    }

    @Test func unspacedEdgesNeverStartIt() {
        let learned = store()
        for _ in 0..<20 {
            learned.mixedSpacing(.spacedByUser)
            learned.mixedSpacing(.spacedByUser)
            learned.mixedSpacing(.unspaced)
        }
        #expect(!learned.spacesMixedText)
        on(learned)
        #expect(learned.spacesMixedText)
    }

    @Test func forgettingTheRowOrEverythingTurnsItOff() throws {
        let learned = store()
        on(learned)
        learned.forget(try #require(rows(learned).first))
        #expect(!learned.spacesMixedText && rows(learned).isEmpty)
        #expect(learned.mixedSpacing(.spacedByUser) == nil, "the count begins at zero")
        #expect(learned.mixedSpacing(.spacedByUser) == nil && learned.mixedSpacing(.spacedByUser) == .started)
        learned.forgetAll()
        #expect(!learned.spacesMixedText && rows(learned).isEmpty)
    }

    @Test func theHabitIsKeptInTheFile() {
        let file = TestScratch.temporary("mixed-spacing-\(UUID().uuidString).json")
        let learned = store(file)
        on(learned)
        #expect(learned.flush())
        #expect(store(file).spacesMixedText)
    }

    @Test func anOldFileWithoutTheKeyStillLoads() throws {
        let file = TestScratch.temporary("mixed-spacing-old-\(UUID().uuidString).json")
        try Data(#"{"typosOff":{"com.example.chat":{"app":"com.example.chat","since":0}},"picks":[]}"#.utf8).write(to: file)
        let learned = store(file)
        #expect(!learned.spacesMixedText && learned.typosOff(in: "com.example.chat"))
        on(learned)
        #expect(learned.spacesMixedText && learned.typosOff(in: "com.example.chat"))
    }
}
