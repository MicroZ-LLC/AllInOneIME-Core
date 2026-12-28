import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension LettersAsTypedTests {
    @Test func chinesePickedForLettersThatCameFirstAnywayIsFirstAgain() async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.englishWords = ["wdnmd"]
            let store = Self.store()
            let host = host(config, store: store)
            #expect(offered("wdnmd", host) == ["wdnmd", "我的你们的", "我的"])
            pick(2, for: "wdnmd", host)
            #expect(host.document == "我的你们的" && offered("wdnmd", host) == ["我的你们的", "wdnmd", "我的"])
            putInAsTyped("wdnmd", host)
            #expect(offered("wdnmd", host).first == "我的你们的")
            putInAsTyped("wdnmd", host)
            #expect(offered("wdnmd", host).first == "wdnmd")
            pick(1, for: "wsm", host)
            #expect(store.asTyped("wsm") == nil && offered("wsm", host) == ["为什么", "我说吗"])
        }
    }

    @Test func aFirstPageOfRemovedLettersAloneIsSkipped() {
        let base = PagesEngine(["cs": ["测试"], "css": ["css", "css", "css", "css", "css", "测试时"]])
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        engine.lettersAsTyped = { $0 == "css" ? LettersAsTyped(inARow: 0, last: Date(), removed: true) : nil }
        for letter in "css".utf8 {
            _ = engine.processKey(Int32(letter), mask: 0)
            _ = engine.snapshot()
        }
        #expect(engine.snapshot().candidates.map(\.text) == ["测试时"])
    }

    @Test(arguments: [("wdnmd", true, true), ("wdnmd", false, true), ("css", true, false)])
    func lettersFirstOnlyBecauseOfEnglishBeforeStartNoRecord(_ letters: String, _ englishBefore: Bool, _ recorded: Bool) {
        let engine = EnglishWordsEngine(
            base: FilteringEngine(["wdnmd": ["我的你们的"], "css": ["测试时"]]), dictionary: EnglishDictionary(["css"]),
            words: ["wdnmd"])
        engine.lettersAsTyped = { _ in nil }
        engine.englishBefore = englishBefore
        Self.type(letters, engine)
        #expect(engine.snapshot().candidates.first?.text == letters && engine.cameFirst(letters) == recorded)
    }

    @Test(arguments: [(["笑死我了"], 1), (["笑死我了"], 2), (["笑死我了", "xswl"], 2)])
    func downStaysOnTheLastRow(_ librimes: [String], _ inARow: Int) {
        let engine = EnglishWordsEngine(base: FilteringEngine(["xswl": librimes]), dictionary: EnglishDictionary([]))
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: inARow, last: Date()) }
        Self.type("xswl", engine)
        let rows = engine.snapshot().candidates.map(\.text)
        #expect(rows == (inARow == 1 ? ["笑死我了", "xswl"] : ["xswl", "笑死我了"]))
        for _ in 0..<3 {
            #expect(engine.processKey(RimeKey.down, mask: 0) && engine.snapshot().highlighted == 1)
        }
        _ = engine.processKey(RimeKey.space, mask: 0)
        #expect(engine.takeCommit() == rows[1])
    }

    @Test(arguments: [["笑死我了", "像素文理"], ["笑死我了", "xswl", "像素文理"]])
    func afterRemovingTheLettersSpacePutsInTheHighlightedRow(_ librimes: [String]) async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.candidateLayout = .vertical
            let settings = config
            let engine = FilteringEngine(["xswl": librimes]), store = Self.store()
            store.typedAsLetters("xswl")
            var services = SessionServices(loadSettings: { settings })
            services.levelOne = { .engine(engine) }
            services.englishDictionary = { EnglishDictionary(["hello"]) }
            services.learned = store
            let host = FakeHost(services: services)
            host.focus()
            host.type("xswl")
            #expect(host.press(FakeHost.down) && host.composer.engineState.highlighted == 1)
            #expect(host.composer.engineState.candidates.map(\.text) == ["笑死我了", "xswl", "像素文理"])
            engine.told = []
            #expect(host.press(DeleteKeys.controlForwardDelete))
            #expect(host.composer.engineState.candidates.map(\.text) == ["笑死我了", "像素文理"])
            #expect(host.composer.engineState.highlighted == 1)
            #expect(engine.told.allSatisfy { !$0.hasPrefix("list") }, "\(engine.told)")
            host.press(FakeHost.space)
            #expect(host.document == "像素文理" && store.asTyped("xswl")?.place == .never, "\(host.document)")
        }
    }
}
