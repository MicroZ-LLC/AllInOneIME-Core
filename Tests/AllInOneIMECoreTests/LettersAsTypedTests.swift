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

    static let pages = [
        "xswl": ["笑死我了", "像素文理"], "css": ["测试时", "粗俗说"], "wsm": ["为什么", "我说吗"], "women": ["我们", "我门"],
        "nihao": ["你好", "拟好"], "hao": ["好", "号"], "ta": ["他", "她"], "wdnmd": ["我的你们的", "我的"], "hhh": ["哈哈哈", "嘿嘿嘿"],
    ]

    static var settings: Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        return config
    }

    static func store(_ file: URL? = nil) -> LearnedStore {
        LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    }

    func host(_ config: Config = Self.settings, kept: Kept = Kept(), store: LearnedStore = Self.store(),
              secure: @escaping () -> Bool = { false }, valid: @escaping () -> Bool = { true }) -> FakeHost {
        let engine = FakeEngine()
        engine.dictionary = Self.pages
        var services = SessionServices(loadSettings: { config })
        services.levelOne = { .engine(engine) }
        services.englishDictionary = { EnglishDictionary(["hello", "css", "women", "hao"]) }
        services.learnEnglishWord = { kept.words.append($0) }
        services.removeCandidate = { kept.removed.append($0) }
        services.secureInputActive = secure
        services.suggestions.settingsValid = valid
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

    @Test func rememberedTheFirstTimeAndFirstFromTheSecond() async {
        await withInterfaceLanguage("en") {
            let kept = Kept()
            let host = host(kept: kept)
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            putInAsTyped("xswl", host)
            #expect(host.document == "xswl" && kept.words == ["xswl"])
            #expect(offered("xswl", host) == ["笑死我了", "xswl", "像素文理"])
            putInAsTyped("xswl", host)
            #expect(offered("xswl", host) == ["xswl", "笑死我了", "像素文理"])
            host.type("xswl")
            host.press(FakeHost.space)
            #expect(host.document == "xswlxswl xswl" && kept.words == ["xswl"], "\(host.document) \(kept.words)")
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

    @Test func lettersFromAnotherMacPickedTwiceComeFirst() async {
        await withInterfaceLanguage("en") {
            var config = Self.settings
            config.englishWords = ["xswl"]
            let host = host(config)
            #expect(offered("xswl", host) == ["笑死我了", "xswl", "像素文理"])
            pick(2, for: "xswl", host)
            #expect(offered("xswl", host).first == "笑死我了")
            pick(2, for: "xswl", host)
            #expect(offered("xswl", host) == ["xswl", "笑死我了", "像素文理"])
        }
    }

    @Test(arguments: [["css", "测试时", "粗俗说"], ["测试时", "粗俗说", "css"]])
    func lettersLibrimeOffersItselfGoTheSameWay(_ page: [String]) {
        let base = FakeEngine()
        base.dictionary = ["css": page]
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]))
        var kept = LettersAsTyped(chineseFirst: true, last: Date())
        engine.lettersAsTyped = { [kept] _ in kept }
        engine.type("css")
        #expect(engine.snapshot().candidates.map(\.text) == ["测试时", "css", "粗俗说"])
        for _ in 0..<LettersAsTyped.firstAfter { kept.typedAgain() }
        engine.lettersAsTyped = { [kept] _ in kept }
        #expect(engine.snapshot().candidates.map(\.text) == ["css", "测试时", "粗俗说"])
    }

    @Test func aWordOfTheEnglishDictionaryGoesFirstTheSameWay() async {
        await withInterfaceLanguage("en") {
            let kept = Kept()
            let host = host(kept: kept)
            putInAsTyped("css", host)
            #expect(offered("css", host) == ["测试时", "css", "粗俗说"])
            putInAsTyped("css", host)
            #expect(offered("css", host) == ["css", "测试时", "粗俗说"])
            pick(2, for: "css", host)
            #expect(offered("css", host) == ["测试时", "css", "粗俗说"])
            #expect(kept.words.isEmpty, "the dictionary has it: \(kept.words)")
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
            let kept = Kept(), store = Self.store()
            let host = host(kept: kept, store: store)
            let before = offered(pinyin, host)
            putInAsTyped(pinyin, host, times: 4)
            #expect(offered(pinyin, host) == before && before == Self.pages[pinyin], "\(before)")
            #expect(kept.words.isEmpty && !store.keepsAnything)
        }
    }

    @Test func nothingIsKeptWhereTheInputMethodDoesntLearn() async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            var secure = false
            let anywhere = host(kept: kept, store: store, secure: { secure })
            for _ in 0..<2 {
                anywhere.type("xswl")
                secure = true
                anywhere.press(FakeHost.enter)
                secure = false
            }
            let password = host(kept: kept, store: store)
            (password.readsWhatIsWanted, password.passwordField) = (true, true)
            putInAsTyped("xswl", password, times: 2)
            let terminal = host(kept: kept, store: store)
            terminal.terminal = true
            putInAsTyped("xswl", terminal, times: 2)
            let vault = host(kept: kept, store: store)
            vault.app = "com.1password.1password"
            vault.focus()
            putInAsTyped("xswl", vault, times: 2)
            var noAI = Self.settings
            noAI.appProfiles["com.example.editor"] = AppProfile(noAI: true)
            putInAsTyped("xswl", host(noAI, kept: kept, store: store), times: 2)
            var off = Self.settings
            off.learnsEnglishWords = false
            putInAsTyped("xswl", host(off, kept: kept, store: store), times: 2)
            var hidden = Self.settings
            hidden.redaction.customWords = ["xswl"]
            putInAsTyped("xswl", host(hidden, kept: kept, store: store), times: 2)
            #expect(kept.words.isEmpty && !store.keepsAnything, "\(kept.words)")
        }
    }

    @Test func aPickInAPasswordFieldChangesNoOrder() async {
        await withInterfaceLanguage("en") {
            let host = host()
            putInAsTyped("xswl", host, times: 2)
            host.type("xswl")
            host.secure = true
            host.press(k("2"))
            host.secure = false
            #expect(offered("xswl", host).first == "xswl")
        }
    }

    @Test func aPickWhereTheInputMethodDoesntLearnChangesNoOrder() async throws {
        try await withInterfaceLanguage("en") {
            let store = Self.store()
            var config = Self.settings
            config.englishWords = ["xswl"]
            putInAsTyped("xswl", host(config, store: store), times: 2)
            let terminal = host(config, store: store)
            terminal.terminal = true
            let vault = host(config, store: store)
            vault.app = "com.1password.1password"
            vault.focus()
            var noAI = config
            noAI.appProfiles["com.example.editor"] = AppProfile(noAI: true)
            var off = config
            off.learnsEnglishWords = false
            let places = [terminal, vault, host(noAI, store: store), host(off, store: store), host(config, store: store, valid: { false })]
            for (number, place) in places.enumerated() {
                place.type("xswl")
                let chinese = try #require(place.composer.engineState.candidates.firstIndex { $0.text == "笑死我了" })
                place.press(k(String(chinese + 1)))
                #expect(store.asTyped("xswl")?.comeFirst == true, "place \(number)")
            }
            pick(2, for: "xswl", host(config, store: store))
            #expect(store.asTyped("xswl")?.comeFirst == false)
        }
    }

    @Test(arguments: ["xswl", "css"])
    func nothingIsKeptUntilTheSettingsParse(_ letters: String) async {
        await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store()
            var valid = false
            let host = host(kept: kept, store: store, valid: { valid })
            putInAsTyped(letters, host, times: 2)
            #expect(kept.words.isEmpty && !store.keepsAnything)
            valid = true
            host.focus()
            #expect(kept.words == (letters == "css" ? [] : [letters]), "\(kept.words)")
            #expect(store.asTyped(letters)?.comeFirst == true)
        }
    }

    @Test func aChineseWordPickedIsFirstAfterEnglishToo() {
        let base = FakeEngine()
        base.dictionary = Self.pages
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary(["css"]))
        engine.englishBefore = true
        func first() -> String? {
            for letter in "css" { _ = engine.processKey(Int32(letter.asciiValue ?? 0), mask: 0) }
            defer { engine.clearComposition() }
            return engine.snapshot().candidates.first?.text
        }
        #expect(first() == "css")
        engine.lettersAsTyped = { _ in LettersAsTyped(chineseFirst: true, last: Date()) }
        #expect(first() == "测试时")
    }

    @Test func removedOnceTheyArentRememberedAgain() async throws {
        let file = TestScratch.temporary("letters-removed-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInterfaceLanguage("en") {
            let kept = Kept(), store = Self.store(file)
            let host = host(kept: kept, store: store)
            putInAsTyped("xswl", host, times: 2)
            #expect(store.flush())
            let learned = try String(contentsOf: file, encoding: .utf8)
            #expect(learned.contains("xswl"))
            host.type("xswl")
            #expect(host.press(DeleteKeys.controlForwardDelete))
            host.press(FakeHost.escape)
            #expect(kept.removed == ["xswl"])
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            putInAsTyped("xswl", host, times: 3)
            #expect(offered("xswl", host) == ["笑死我了", "像素文理"])
            #expect(kept.words == ["xswl"], "\(kept.words)")
            #expect(store.flush())
            let forgotten = try String(contentsOf: file, encoding: .utf8)
            #expect(!forgotten.contains("xswl"))
        }
    }

    @Test func removedInTheSettingsTheirOrderIsForgottenToo() throws {
        let file = TestScratch.temporary("letters-\(UUID().uuidString).json"), url = TestScratch.temporary("\(UUID().uuidString).json")
        defer { [file, url].forEach { try? FileManager.default.removeItem(at: $0) } }
        var config = Self.settings
        config.englishWords = ["xswl"]
        try config.write(to: url)
        let store = Self.store(file)
        for _ in 0..<2 { store.typedAsLetters("xswl", known: true) }
        SettingsStore(configURL: url).removeEnglishWord("xswl", forgottenBy: store)
        #expect(store.flush() && Self.store(file).asTyped("xswl") == nil)
        #expect(try Config.load(from: url).englishWords.isEmpty)
    }

    @Test func theOrderOutlivesARestart() async throws {
        let file = TestScratch.temporary("letters-as-typed-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInterfaceLanguage("en") {
            let store = Self.store(file)
            putInAsTyped("xswl", host(store: store), times: 2)
            #expect(store.flush())
            var config = Self.settings
            config.englishWords = ["xswl"]
            let later = host(config, store: Self.store(file))
            #expect(offered("xswl", later) == ["xswl", "笑死我了", "像素文理"])
            store.forgetAll()
            #expect(store.flush() && !store.keepsAnything)
            let forgotten = host(config, store: Self.store(file))
            #expect(offered("xswl", forgotten).first == "笑死我了")
            try Data(#"{"lettersAsTyped":{"xswl":"yes"},"switchHints":{"a":1}}"#.utf8).write(to: file)
            #expect(Self.store(file).keepsAnything && Self.store(file).asTyped("xswl")?.comeFirst == nil)
        }
    }

    @Test func theLatestAreKept() {
        let store = Self.store()
        let letters = (0...LearnedStore.lettersKept).map { "word\($0)" }
        for (at, word) in letters.enumerated() {
            store.typedAsLetters(word, known: true, at: Date(timeIntervalSince1970: Double(at)))
            store.typedAsLetters(word, known: true, at: Date(timeIntervalSince1970: Double(at)))
        }
        #expect(store.asTyped(letters[0])?.comeFirst == nil)
        #expect(letters.dropFirst().allSatisfy { store.asTyped($0)?.comeFirst == true })
    }

    @Test func lettersPickedLatelyAreKept() {
        let store = Self.store()
        for at in 0..<LearnedStore.lettersKept {
            store.typedAsLetters("word\(at)", known: true, at: Date(timeIntervalSince1970: Double(at)))
            store.typedAsLetters("word\(at)", known: true, at: Date(timeIntervalSince1970: Double(at)))
        }
        store.picked("word0", forLetters: "word0", at: Date(timeIntervalSince1970: 1000))
        store.typedAsLetters("more", known: true, at: Date(timeIntervalSince1970: 1001))
        #expect(store.asTyped("word0")?.comeFirst == true && store.asTyped("word1") == nil)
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
