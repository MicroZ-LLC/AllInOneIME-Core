import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private enum Fake {
    static let phrase = "Example phrase"
}

private final class HighlightEngine: PinyinEngine {
    static let pinyin = ["shishi": ["事实", "实施", "时事"], "wo": ["我", "窝", "握"]]
    static let wubi = ["wqvb": ["你好", "您好"], "trnt": ["我", "特性"]]
    static let marks: [Character: String] = [",": "，", ".": "。", ";": "；", ":": "：", "?": "？", "!": "！", "\\": "、",
                                            "[": "【", "]": "】"]

    private var dictionary = HighlightEngine.pinyin
    private var wubiSelected = false
    private var input = ""
    private var highlighted = 0
    private var ascii = false
    private var pending: String?
    private(set) var keys: [Int32] = []

    private var words: [String] { input.isEmpty ? [] : dictionary[input] ?? [input] }

    func selectSchema(_ id: String) -> Bool {
        wubiSelected = id == "wubi86"
        dictionary = wubiSelected ? Self.wubi : Self.pinyin
        return true
    }

    var language: Language { .chinese }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        if ascii || mask & RimeKey.releaseMask != 0 { return false }
        keys.append(keycode)
        let composing = !input.isEmpty
        switch keycode {
        case 0x61...0x7A:
            input.append(Character(Unicode.Scalar(UInt8(keycode))))
            highlighted = 0
            return true
        case RimeKey.space where composing:
            return commit(words[highlighted])
        case 0x31...0x39 where composing:
            let place = Int(keycode - 0x31)
            return words.indices.contains(place) ? commit(words[place]) : true
        case RimeKey.returnKey where composing:
            return commit(input)
        case RimeKey.backSpace where composing:
            input.removeLast()
            highlighted = 0
            return true
        case RimeKey.escape where composing:
            input = ""
            return true
        case RimeKey.down where composing:
            highlighted = min(highlighted + 1, words.count - 1)
            return true
        case RimeKey.up where composing:
            highlighted = max(highlighted - 1, 0)
            return true
        case 0x5B where composing && !wubiSelected:
            return commit(String(words[highlighted].prefix(1)))
        case 0x5D where composing && !wubiSelected:
            return commit(String(words[highlighted].suffix(1)))
        default:
            if (0x20...0x7E).contains(keycode), let mark = Self.marks[Character(Unicode.Scalar(UInt8(keycode)))] {
                if composing { emit(words[highlighted]) }
                input = ""
                highlighted = 0
                emit(mark)
                return true
            }
            return composing
        }
    }

    private func commit(_ text: String) -> Bool {
        emit(text)
        input = ""
        highlighted = 0
        return true
    }

    private func emit(_ text: String) { pending = (pending ?? "") + text }

    func takeCommit() -> String? {
        defer { pending = nil }
        return pending
    }

    func snapshot() -> EngineSnapshot {
        EngineSnapshot(isComposing: !input.isEmpty, preedit: input, cursor: input.count,
                       candidates: words.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                       highlighted: highlighted, isAsciiMode: ascii)
    }

    func selectCandidate(onPage index: Int) -> Bool {
        guard words.indices.contains(index) else { return false }
        return commit(words[index])
    }

    func deleteCandidate(onPage index: Int) -> Bool { false }
    func setRemovedCandidates(_ texts: [String]) {}

    func commitComposition() -> String? {
        guard !input.isEmpty else { return nil }
        _ = commit(words[highlighted])
        return takeCommit()
    }

    var rawInput: String { input }
    func clearComposition() {
        input = ""
        highlighted = 0
    }
    func setAsciiMode(_ on: Bool) { ascii = on }
}

private final class HighlightRig {
    final class World: @unchecked Sendable {
        var config: Config
        var replacements: [String: String]
        var reads = 0

        init(_ config: Config, _ replacements: [String: String]) {
            self.config = config
            self.replacements = replacements
        }
    }

    let world: World
    let engine = HighlightEngine()
    let host: FakeHost

    init(_ replacements: [String: String] = [:], layout: CandidateArrangement = .vertical,
         englishDictionary: [String]? = nil, settings: (inout Config) -> Void = { _ in }) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.candidateLayout = layout
        settings(&config)
        let world = World(config, replacements)
        self.world = world
        var services = SessionServices(loadSettings: { world.config })
        let engine = self.engine
        services.levelOne = { .engine(engine) }
        services.textReplacements = {
            world.reads += 1
            return world.replacements
        }
        let dictionary = englishDictionary.map { EnglishDictionary($0) }
        services.englishDictionary = { dictionary }
        host = FakeHost(services: services)
        host.focus()
    }

    var rows: [String] { host.panel?.rows.map(\.text) ?? [] }
    var highlighted: Int? { host.panel?.highlighted }

    @discardableResult
    func type(_ keys: String) -> [String] {
        host.type(keys)
        return rows
    }

    func browse(_ times: Int = 1) {
        let key = world.config.candidateLayout == .horizontal ? FakeHost.right : FakeHost.down
        for _ in 0..<times { host.press(key) }
    }

    var ended: Bool { engine.rawInput.isEmpty && host.marked.isEmpty && rows.isEmpty }
}

@Suite("Highlighted candidate and punctuation", .serialized)
struct HighlightedCandidateKeysAcceptanceTests {
    static let marks: [(String, String)] = [(",", "，"), (".", "。"), (";", "；"), (":", "："), ("?", "？"), ("!", "！"),
                                            ("\\", "、")]
    static let layouts: [CandidateArrangement] = [.vertical, .horizontal]

    @Test(arguments: layouts, marks)
    func anOrdinaryCandidateBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement, _ mark: (String, String)) throws {
        let rig = HighlightRig(layout: layout)
        #expect(rig.type("shishi") == ["事实", "实施", "时事"])
        #expect(rig.highlighted == 0)
        rig.browse()
        try #require(rig.highlighted == 1, "\(layout): the browsing key moved the highlight: \(String(describing: rig.highlighted))")
        rig.host.type(mark.0)
        #expect(rig.host.document == "实施" + mark.1, "\(layout) then \(mark.0): \(rig.host.document)")
        #expect(rig.ended, "\(rig.rows)")
    }

    @Test(arguments: layouts)
    func theThirdRowBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement) throws {
        let rig = HighlightRig(layout: layout)
        rig.type("shishi")
        rig.browse(2)
        try #require(rig.highlighted == 2)
        rig.host.type(",")
        #expect(rig.host.document == "时事，")
    }

    @Test(arguments: layouts)
    func bracketsPickACharacterOfTheCandidateBrowsedTo(_ layout: CandidateArrangement) throws {
        let first = HighlightRig(layout: layout)
        first.type("shishi")
        first.browse()
        try #require(first.highlighted == 1)
        first.host.type("[")
        #expect(first.host.document == "实", "\(layout) [: \(first.host.document)")
        #expect(first.ended)
        let last = HighlightRig(layout: layout)
        last.type("shishi")
        last.browse()
        try #require(last.highlighted == 1)
        last.host.type("]")
        #expect(last.host.document == "施", "\(layout) ]: \(last.host.document)")
        #expect(last.ended)
    }

    @Test func withNothingBrowsedTheFirstRowGoesInBeforeTheMark() {
        let rig = HighlightRig()
        rig.type("shishi")
        rig.host.type(",")
        #expect(rig.host.document == "事实，")
        rig.type("shishi")
        rig.host.type("[")
        #expect(rig.host.document == "事实，事")
    }

    @Test(arguments: layouts, marks)
    func theTextReplacementBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement, _ mark: (String, String)) throws {
        let rig = HighlightRig(["shishi": Fake.phrase], layout: layout)
        #expect(rig.type("shishi") == ["事实", Fake.phrase, "实施", "时事"])
        #expect(rig.highlighted == 0)
        rig.browse()
        try #require(rig.highlighted == 1, "\(layout): the phrase highlighted: \(String(describing: rig.highlighted))")
        rig.host.type(mark.0)
        #expect(rig.host.document == Fake.phrase + mark.1, "\(layout) then \(mark.0): \(rig.host.document)")
        #expect(rig.ended, "\(rig.rows)")
    }

    @Test(arguments: layouts)
    func theRowAfterTheTextReplacementBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement) throws {
        let rig = HighlightRig(["shishi": Fake.phrase], layout: layout)
        rig.type("shishi")
        rig.browse(2)
        try #require(rig.highlighted == 2)
        rig.host.type(",")
        #expect(rig.host.document == "实施，", "\(rig.host.document)")
    }

    @Test func browsedBackOffTheTextReplacementTheFirstRowGoesIn() throws {
        let rig = HighlightRig(["shishi": Fake.phrase])
        rig.type("shishi")
        rig.host.press(FakeHost.down)
        rig.host.press(FakeHost.up)
        try #require(rig.highlighted == 0)
        rig.host.type(",")
        #expect(rig.host.document == "事实，")
    }

    @Test(arguments: ["[", "]"])
    func aBracketOnTheTextReplacementNeverPutsInTheFirstRow(_ bracket: String) throws {
        let rig = HighlightRig(["shishi": Fake.phrase])
        rig.type("shishi")
        rig.browse()
        try #require(rig.highlighted == 1)
        rig.host.type(bracket)
        #expect(!rig.host.document.contains("事") && !rig.host.document.contains("实"),
                "\(bracket) on the phrase put in the first row's: \(rig.host.document)")
    }

    @Test(arguments: layouts)
    func anEnglishWordBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement) throws {
        let rig = HighlightRig(layout: layout, englishDictionary: []) { $0.englishWords = ["Shishi"] }
        let rows = rig.type("shishi")
        try #require(rows.first == "事实" && rows.dropFirst().first == "Shishi", "the word second: \(rows)")
        rig.browse()
        try #require(rig.highlighted == 1)
        rig.host.type(",")
        #expect(rig.host.document == "Shishi，", "\(layout): \(rig.host.document)")
        #expect(rig.ended)
    }

    @Test(arguments: layouts)
    func inWubiTheCandidateBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement) throws {
        let rig = HighlightRig(layout: layout) { $0.pinyinScheme = "wubi86" }
        #expect(rig.type("wqvb") == ["你好", "您好"])
        rig.browse()
        try #require(rig.highlighted == 1)
        rig.host.type(",")
        #expect(rig.host.document == "您好，", "\(layout): \(rig.host.document)")
        #expect(rig.ended)
    }

    @Test(arguments: layouts)
    func inWubiTheTextReplacementBrowsedToGoesInBeforeTheMark(_ layout: CandidateArrangement) throws {
        let rig = HighlightRig(["wqvb": Fake.phrase], layout: layout) { $0.pinyinScheme = "wubi86" }
        #expect(rig.type("wqvb") == ["你好", Fake.phrase, "您好"])
        rig.browse()
        try #require(rig.highlighted == 1)
        rig.host.type(",")
        #expect(rig.host.document == Fake.phrase + "，", "\(layout): \(rig.host.document)")
        #expect(rig.ended)
    }

    @Test(arguments: ["[", "]"])
    func inWubiABracketPutsInTheCandidateBrowsedToBeforeItsMark(_ bracket: String) throws {
        let mark = bracket == "[" ? "【" : "】"
        let ordinary = HighlightRig { $0.pinyinScheme = "wubi86" }
        ordinary.type("wqvb")
        ordinary.browse()
        try #require(ordinary.highlighted == 1)
        ordinary.host.type(bracket)
        #expect(ordinary.host.document == "您好" + mark, "\(ordinary.host.document)")
        let phrase = HighlightRig(["wqvb": Fake.phrase]) { $0.pinyinScheme = "wubi86" }
        #expect(phrase.type("wqvb") == ["你好", Fake.phrase, "您好"])
        phrase.browse()
        try #require(phrase.highlighted == 1)
        phrase.host.type(bracket)
        #expect(phrase.host.document == Fake.phrase + mark, "\(phrase.host.document)")
    }

    @Test func offTheListIsNeverAskedForAndTurnedOnLaterItIs() {
        let rig = HighlightRig(["shishi": Fake.phrase]) { $0.textReplacements = false }
        for keys in ["shishi", "wo", "xyz"] {
            rig.type(keys)
            rig.host.press(FakeHost.escape)
        }
        rig.type("shishi")
        rig.host.press(FakeHost.space)
        #expect(rig.world.reads == 0, "asked for the list \(rig.world.reads) times with the switch off")
        #expect(rig.host.document == "事实")
        rig.world.config.textReplacements = true
        _ = rig.host.inInterface { rig.host.session.applySettings() }
        #expect(rig.world.reads == 0, "asked for the list as the switch turned on, before a composition")
        #expect(rig.type("shishi") == ["事实", Fake.phrase, "实施", "时事"])
        #expect(rig.world.reads == 1)
    }
}
