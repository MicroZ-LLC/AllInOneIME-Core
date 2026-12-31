import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct LettersAsTypedTests {
    final class Kept: @unchecked Sendable {
        var words: [String] = []
        var removed: [String] = []
    }

    final class FieldAnswer: @unchecked Sendable {
        var known = false
    }

    static let pages = [
        "xswl": ["笑死我了", "像素文理"], "css": ["测试时", "粗俗说"], "wsm": ["为什么", "我说吗"], "women": ["我们", "我门"],
        "nihao": ["你好", "拟好"], "hao": ["好", "号"], "ta": ["他", "她"], "wdnmd": ["我的你们的", "我的"], "hhh": ["哈哈哈", "嘿嘿嘿"],
        "gpt": ["GPT", "公平贴"],
    ]

    static var settings: Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.commandTrigger = "@"
        config.setOrder([Language.chinese, .english])
        return config
    }

    static func store(_ file: URL? = nil) -> LearnedStore {
        LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    }

    func host(
        _ config: Config = Self.settings, kept: Kept = Kept(), store: LearnedStore = Self.store(),
        replacements: [String: String] = [:], secure: @escaping () -> Bool = { false },
        valid: @escaping () -> Bool = { true }
    ) -> FakeHost {
        let engine = FakeEngine()
        engine.dictionary = Self.pages
        var services = SessionServices(loadSettings: { config })
        services.levelOne = { .engine(engine) }
        services.englishDictionary = { EnglishDictionary(["hello", "css", "women", "hao"]) }
        services.learnEnglishWord = { kept.words.append($0) }
        services.removeCandidate = { kept.removed.append($0) }
        services.secureInputActive = secure
        services.suggestions.settingsValid = valid
        services.textReplacements = { replacements }
        services.learned = store
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func putInAsTyped(_ letters: String, _ host: FakeHost, times: Int = 1) {
        for _ in 0..<times {
            host.type(letters)
            host.press(FakeHost.enter)
        }
    }

    func offered(_ letters: String, _ host: FakeHost) -> [String] {
        host.type(letters)
        defer { host.press(FakeHost.escape) }
        return host.composer.engineState.candidates.map(\.text)
    }

    func pick(_ number: Int, for letters: String, _ host: FakeHost) {
        host.type(letters)
        host.press(k(String(number)))
    }

    static func type(_ letters: String, _ engine: EnglishWordsEngine) {
        for letter in letters.utf8 { _ = engine.processKey(Int32(letter), mask: 0) }
    }

    @Test func rememberedTheFirstTimeAndFirstFromTheSecond() async {
        await withInterfaceLanguage("en") {
            let kept = Kept()
            let host = host(kept: kept)
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            putInAsTyped("xswl", host)
            #expect(host.document == "xswl")
            #expect(offered("xswl", host) == ["笑死我了", "xswl", "像素文理"])
            putInAsTyped("xswl", host)
            #expect(offered("xswl", host) == ["xswl", "笑死我了", "像素文理"])
            host.type("xswl")
            host.press(FakeHost.space)
            #expect(host.document == "xswlxswl xswl", "\(host.document)")
            #expect(kept.words.isEmpty, "never in the settings, which iCloud syncs: \(kept.words)")
        }
    }

    @Test func aChineseWordPickedOnceIsFirstAgain() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("xswl", host, times: 5)
            pick(2, for: "xswl", host)
            #expect(host.document.hasSuffix("笑死我了"), "\(host.document)")
            #expect(offered("xswl", host) == ["笑死我了", "xswl", "像素文理"])
            putInAsTyped("xswl", host)
            #expect(offered("xswl", host).first == "笑死我了", "once since")
            putInAsTyped("xswl", host)
            #expect(offered("xswl", host).first == "xswl", "twice since")
        }
    }

    @Test func aChineseWordBetweenStartsTheCountOver() async {
        await withInterfaceLanguage("en") {
            let host = host()
            for _ in 0..<3 {
                putInAsTyped("xswl", host)
                pick(1, for: "xswl", host)
            }
            #expect(offered("xswl", host).first == "笑死我了")
        }
    }

    @Test(arguments: [("Example phrase", 0), ("XSWL", 2)])
    func aPhraseOfTheUsersOwnPickedStartsTheCountOverToo(_ phrase: String, _ inARow: Int) async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            let host = host(store: store, replacements: ["xswl": phrase])
            store.typedAsLetters("xswl")
            store.typedAsLetters("xswl")
            host.type("xswl")
            let at = host.composer.engineState.candidates.firstIndex { $0.text == phrase } ?? 8
            host.press(k(String(at + 1)))
            #expect(host.document == phrase && store.asTyped("xswl")?.inARow == inARow, "\(host.document)")
        }
    }

    @Test func aMarkAfterEscIsNoPick() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            host.press(FakeHost.escape)
            host.press(k(","))
            #expect(host.document == "xswlxswl，", "\(host.document)")
            #expect(offered("xswl", host).first == "xswl")
        }
    }

    @Test func otherLettersBetweenDont() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("xswl", host)
            pick(1, for: "nihao", host)
            putInAsTyped("wsm", host)
            putInAsTyped("xswl", host)
            #expect(offered("xswl", host).first == "xswl")
            #expect(offered("wsm", host) == ["为什么", "wsm", "我说吗"])
        }
    }

    @Test func theLettersPickedFromTheListCountToo() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("xswl", host)
            pick(2, for: "xswl", host)
            #expect(host.document == "xswl xswl")
            #expect(offered("xswl", host).first == "xswl")
        }
    }

    @Test(arguments: [["css", "测试时", "粗俗说"], ["测试时", "粗俗说", "css"]])
    func lettersLibrimeOffersItselfGoTheSameWay(_ page: [String]) {
        let base = FakeEngine()
        base.dictionary = ["css": page]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        Self.type("css", engine)
        func offered(inARow: Int) -> [String] {
            engine.lettersAsTyped = { _ in LettersAsTyped(inARow: inARow, last: Date()) }
            return engine.snapshot().candidates.map(\.text)
        }
        #expect(offered(inARow: 0) == ["测试时", "css", "粗俗说"])
        #expect(offered(inARow: 1) == (page.first == "css" ? page : ["测试时", "css", "粗俗说"]))
        #expect(offered(inARow: LettersAsTyped.firstAfter) == ["css", "测试时", "粗俗说"])
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 0, last: Date(), removed: true) }
        #expect(engine.snapshot().candidates.map(\.text) == ["测试时", "粗俗说"])
    }

    @Test func aFullPageGivesALongerWordsRowToTheLetters() {
        let base = FakeEngine()
        base.dictionary = ["css": ["测", "试", "时", "粗", "俗", "说", "从"]]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]), words: ["cssone", "csstwo", "cssthree"])
        Self.type("css", engine)
        #expect(engine.snapshot().candidates.count == 10)
        for (inARow, place) in [(1, 1), (2, 0)] {
            engine.lettersAsTyped = { _ in LettersAsTyped(inARow: inARow, last: Date()) }
            let shown = engine.snapshot().candidates.map(\.text)
            #expect(shown.count == 10 && shown.firstIndex(of: "css") == place, "\(shown)")
        }
    }

    @Test func aFullPageOfLibrimesKeepsItsRowsBelowTheLetters() {
        let base = FakeEngine()
        let page = "测试时粗俗说从三所四".map(String.init)
        base.dictionary = ["css": page]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 2, last: Date()) }
        Self.type("css", engine)
        let shown = engine.snapshot().candidates
        #expect(shown.map(\.text) == ["css"] + page && shown.last?.label == "" && shown[9].label == "0")
        for _ in 0..<10 { _ = engine.processKey(RimeKey.down, mask: 0) }
        #expect(engine.snapshot().highlighted == 10)
    }

    @Test func aFullPageKeepsLibrimesOtherSpelling() {
        let base = FakeEngine()
        let page = "测试时粗俗说从三所".map(String.init) + ["CSS"]
        base.dictionary = ["css": page]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        engine.englishBefore = true
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 2, last: Date()) }
        Self.type("css", engine)
        let shown = engine.snapshot().candidates.map(\.text)
        #expect(shown.first == "css" && Set(shown) == Set(page + ["css"]) && shown.count == 11, "\(shown)")
    }

    @Test func lettersLibrimeHasNothingForAreOfferedAlone() {
        let base = FakeEngine()
        base.dictionary = ["wdnmd": []]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        Self.type("wdnmd", engine)
        #expect(engine.snapshot().candidates.isEmpty)
        for inARow in 0...2 {
            engine.lettersAsTyped = { _ in LettersAsTyped(inARow: inARow, last: Date()) }
            #expect(engine.snapshot().candidates.map(\.text) == ["wdnmd"] && engine.snapshot().highlighted == 0)
        }
        #expect(engine.processKey(RimeKey.space, mask: 0) && engine.takeCommit() == "wdnmd")
        Self.type("wdnmd", engine)
        _ = engine.processKey(RimeKey.down, mask: 0)
        #expect(engine.commitComposition() == "wdnmd")
    }

    @Test func theMarkTypedAfterARowIsNoPartOfIt() {
        func picked(_ row: String, by keys: [Int32]) -> [String] {
            let base = FakeEngine()
            base.dictionary = ["css": [row]]
            let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
            var out: [String] = []
            engine.rawCommitted = { out.append($0) }
            engine.otherPicked = { text, _ in out.append(text) }
            Self.type("css", engine)
            for key in keys { _ = engine.processKey(key, mask: 0) }
            _ = engine.takeCommit()
            return out
        }
        #expect(picked("css", by: [0x2C]) == ["css"] && picked("CSS", by: [0x2C]) == ["CSS"])
        #expect(picked("css++", by: [0x2C]) == ["css++"] && picked("css++", by: [RimeKey.space]) == ["css++"])
    }

    @Test func removedLettersStayAwayWhereverTheCaretIs() {
        let engine = EnglishWordsEngine(base: FakeEngine(), dictionary: EnglishDictionary([]))
        let rows = ["测试时", "css"].enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) }
        let snap = EngineSnapshot(
            isComposing: true, preedit: "css", cursor: 1, candidates: rows, highlighted: 0)
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 0, last: Date(), removed: true) }
        #expect(engine.layout(snap, raw: "css") == [.base(0)])
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 2, last: Date()) }
        #expect(engine.layout(snap, raw: "css") == [.base(0), .base(1)])
    }

    @Test func removedLettersStayAwayWhenTheyreAllLibrimeOffers() {
        let base = FakeEngine()
        base.dictionary = ["css": ["css"]]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 0, last: Date(), removed: true) }
        Self.type("css", engine)
        #expect(engine.snapshot().candidates.isEmpty)
        #expect(engine.processKey(RimeKey.space, mask: 0) && engine.takeCommit() == "css")
    }

    @Test func theSpellingLibrimeOffersIsNotTheLettersTyped() {
        let base = FakeEngine()
        base.dictionary = ["css": ["CSS", "测试时"]]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        Self.type("css", engine)
        func offered(inARow: Int) -> [String] {
            engine.lettersAsTyped = { _ in LettersAsTyped(inARow: inARow, last: Date()) }
            return engine.snapshot().candidates.map(\.text)
        }
        #expect(offered(inARow: 0) == ["测试时", "css", "CSS"] && engine.snapshot().highlighted == 0)
        #expect(offered(inARow: 1) == ["CSS", "css", "测试时"])
        #expect(offered(inARow: 2) == ["css", "CSS", "测试时"])
        engine.clearComposition()
        base.dictionary = ["css": ["CSS", "Css", "测试时"]]
        Self.type("css", engine)
        #expect(offered(inARow: 0) == ["测试时", "css", "CSS", "Css"] && engine.snapshot().highlighted == 0)
    }

    @Test(arguments: [("css", 2), ("CSS", 1), ("css3", 0), ("css++", 0), ("测试时", 0)])
    func whatPutsChineseFirstAgain(_ text: String, _ inARow: Int) async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            let host = host(store: store)
            putInAsTyped("css", host)
            host.session.englishWords?.otherPicked?(text, "css")
            #expect(store.asTyped("css")?.inARow == inARow, "\(text)")
        }
    }

    @Test(arguments: ["wdnmd", "bydxt"])
    func lettersNeverGoIntoTheSettings(_ letters: String) async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            putInAsTyped(letters, host(kept: kept, store: store), times: 4)
            #expect(kept.words.isEmpty && store.asTyped(letters)?.place == .first, "\(kept.words)")
        }
    }

    @Test func aWordOfTheEnglishDictionaryGoesFirstTheSameWay() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("css", host)
            #expect(offered("css", host) == ["测试时", "css", "粗俗说"])
            putInAsTyped("css", host)
            #expect(offered("css", host) == ["css", "测试时", "粗俗说"])
            pick(2, for: "css", host)
            #expect(offered("css", host) == ["测试时", "css", "粗俗说"])
        }
    }

    @Test func aWordOfTheUsersOwnInAnotherSpellingStaysWhereItIs() async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.englishWords = ["XSWL"]
            let host = host(config)
            #expect(offered("xswl", host) == ["笑死我了", "XSWL", "像素文理"])
            putInAsTyped("xswl", host, times: 2)
            #expect(offered("xswl", host) == ["xswl", "笑死我了", "XSWL", "像素文理"])
            pick(2, for: "xswl", host)
            #expect(offered("xswl", host) == ["笑死我了", "xswl", "XSWL", "像素文理"])
        }
    }

    @Test func lettersNoOneReadsAsPinyinAreSecondTheFirstTimeToo() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("wdnmd", host)
            #expect(offered("wdnmd", host) == ["我的你们的", "wdnmd", "我的"])
            putInAsTyped("wdnmd", host)
            #expect(offered("wdnmd", host).first == "wdnmd")
            putInAsTyped("hhh", host, times: 2)
            #expect(offered("hhh", host).first == "hhh")
        }
    }

    @Test(arguments: ["women", "nihao", "hao", "ta"])
    func wholePinyinIsNeverRemembered(_ pinyin: String) async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            let host = host(store: store)
            let before = offered(pinyin, host)
            putInAsTyped(pinyin, host, times: 4)
            #expect(offered(pinyin, host) == before && before == Self.pages[pinyin], "\(before)")
            #expect(!store.keepsAnything)
        }
    }

    @Test func aChineseWordPickedIsFirstAfterEnglishToo() {
        let base = FakeEngine()
        base.dictionary = Self.pages
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary(["css"]))
        engine.englishBefore = true
        func first() -> String? {
            Self.type("css", engine)
            defer { engine.clearComposition() }
            return engine.snapshot().candidates.first?.text
        }
        #expect(first() == "css")
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 0, last: Date()) }
        #expect(first() == "测试时")
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 1, last: Date(), otherPicked: true) }
        #expect(first() == "测试时", "once since the pick")
        engine.lettersAsTyped = { _ in LettersAsTyped(inARow: 2, last: Date()) }
        #expect(first() == "css")
    }

    @Test func onceSinceAPickIsntFirstAgain() {
        let store = Self.store()
        var places: [LettersAsTyped.Place?] = []
        func step(_ change: () -> Void) {
            change()
            places.append(store.asTyped("css")?.place)
        }
        step { store.typedAsLetters("css") }
        step { store.otherPicked(for: "css") }
        step { store.typedAsLetters("css") }
        step { store.typedAsLetters("css") }
        step { store.otherPicked(for: "css") }
        #expect(places == [.offered, .afterTheFirst, .afterTheFirst, .first, .afterTheFirst])
    }

    @Test func lettersPutIntoACommandCountToo() async {
        await withInterfaceLanguage("en") {
            let store = Self.store()
            let host = host(store: store)
            host.type("@question")
            host.press(FakeHost.tab)
            for _ in 0..<2 {
                host.type("xswl")
                host.press(FakeHost.enter)
            }
            #expect(host.composer.draft.components(separatedBy: "xswl").count == 3 && host.document.isEmpty, "\(host.composer.draft)")
            #expect(store.asTyped("xswl")?.place == .first)
            host.type("xswl")
            #expect(host.composer.engineState.candidates.first?.text == "xswl")
        }
    }

    @Test func whichLettersCount() {
        for letters in ["xswl", "yyds", "wsm", "css", "hhh", "www", "gg", "LLM", "the", "main", "wdnmd", "awsl"] {
            #expect(EnglishWords.isAbbreviation(letters), "\(letters)")
        }
        for letters in ["women", "nihao", "hao", "wo", "an", "xiaomi", "zhogn", "a", "x", "bedrock", "hello", "u1s1", "bcdfgh", "哈"] {
            #expect(!EnglishWords.isAbbreviation(letters), "\(letters)")
        }
        #expect(!EnglishWords.isAbbreviation("xswl", scheme: .xiaohe))
    }
}
