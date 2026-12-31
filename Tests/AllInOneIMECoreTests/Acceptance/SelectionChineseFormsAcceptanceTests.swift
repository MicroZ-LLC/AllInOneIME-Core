import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private func isEnglish(_ word: String) -> Bool { PinyinSelection.isEnglish(word, dictionary: nil) }

private func selection(_ text: String) -> PinyinSelection? { PinyinSelection(text, isEnglish: isEnglish) }

private func isSyllables(_ text: String) -> Bool { PinyinSelection(text) { _ in false } != nil }

private func repeated(_ count: Int, by separator: String = "") -> String {
    Array(repeating: "ni", count: count).joined(separator: separator)
}

private enum Call: Equatable {
    case schema(String), ascii(Bool), removed([String]), clear, key(Int32, Int32), typed(String), take, other(String)

    var isLetters: Bool {
        switch self {
        case .key, .typed: true
        default: false
        }
    }

    var isSetup: Bool {
        switch self {
        case .schema, .ascii, .removed: true
        default: false
        }
    }
}

private protocol LoggingEngine: PinyinEngine {
    var base: FakeEngine { get }
    var calls: [Call] { get set }
    var candidates: [String] { get }
}

extension LoggingEngine {
    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        calls.append(.key(keycode, mask))
        return base.processKey(keycode, mask: mask)
    }

    func takeCommit() -> String? {
        calls.append(.take)
        return base.takeCommit()
    }

    func snapshot() -> EngineSnapshot {
        var shot = base.snapshot()
        shot.candidates = shot.isComposing ? candidates.map { EngineCandidate(label: "1", text: $0) } : []
        return shot
    }

    func selectCandidate(onPage index: Int) -> Bool {
        calls.append(.other("select"))
        return base.selectCandidate(onPage: index)
    }

    func deleteCandidate(onPage index: Int) -> Bool {
        calls.append(.other("delete"))
        return false
    }

    func setRemovedCandidates(_ texts: [String]) { calls.append(.removed(texts)) }

    func commitComposition() -> String? {
        calls.append(.other("commit"))
        return base.commitComposition()
    }

    var rawInput: String { base.rawInput }

    func clearComposition() {
        calls.append(.clear)
        base.clearComposition()
    }

    func setAsciiMode(_ on: Bool) {
        calls.append(.ascii(on))
        base.setAsciiMode(on)
    }

    func selectSchema(_ id: String) -> Bool {
        calls.append(.schema(id))
        return true
    }

    func placeCaret(atLetter letter: Int) -> Bool {
        calls.append(.other("caret"))
        return false
    }

    func forgetTypedDigit() { calls.append(.other("forget digit")) }
}

private final class KeyByKeyEngine: LoggingEngine {
    let base = FakeEngine()
    var calls: [Call] = []
    let candidates: [String]

    init(_ candidates: [String]) { self.candidates = candidates }
}

private final class AllAtOnceEngine: LoggingEngine {
    let base = FakeEngine()
    var calls: [Call] = []
    let candidates: [String]

    init(_ candidates: [String]) { self.candidates = candidates }

    func type(_ letters: String) {
        calls.append(.typed(letters))
        for letter in letters.utf8 { _ = base.processKey(Int32(letter), mask: 0) }
    }
}

private func chineseConfig() -> Config {
    var config = Config.default
    config.setOrder([Language.chinese, .english])
    config.pinyinScheme = nil
    config.removedCandidates = ["窝明天到"]
    return config
}

private func convert(_ text: String, with engine: PinyinEngine) -> String? {
    SelectionConverter(makeEngine: { engine }).chinese(for: text, config: chineseConfig())
}

private func expectSetUpBeforeAndClearedAfter(_ engine: some LoggingEngine, _ comment: Comment,
                                              sourceLocation: SourceLocation = #_sourceLocation) throws {
    let calls = engine.calls
    let first = try #require(calls.firstIndex { $0.isLetters }, comment, sourceLocation: sourceLocation)
    let last = try #require(calls.lastIndex { $0.isLetters }, comment, sourceLocation: sourceLocation)
    let (before, after) = (calls[..<first], calls[(last + 1)...])
    for setup in [Call.schema(PinyinScheme.full.schema), .ascii(false), .removed(["窝明天到"]), .clear] {
        #expect(before.contains(setup), "\(setup) missing before the letters: \(comment)", sourceLocation: sourceLocation)
    }
    #expect(calls[first...last].allSatisfy { $0.isLetters }, "something among the letters: \(comment)", sourceLocation: sourceLocation)
    #expect(after.contains(.clear), "not cleared after: \(comment)", sourceLocation: sourceLocation)
    #expect(!after.contains { $0.isSetup }, "set up after the letters: \(comment)", sourceLocation: sourceLocation)
    #expect(!calls.contains { if case .other = $0 { true } else { false } }, "\(calls)", sourceLocation: sourceLocation)
    #expect(!engine.snapshot().isComposing && engine.rawInput.isEmpty, comment, sourceLocation: sourceLocation)
}

@Suite struct PinyinSelectionLengthAcceptanceTests {
    @Test func aHundredLettersAreTakenAndMoreAreNot() {
        #expect(PinyinSelection.maxLetters == 100)
        #expect(selection(repeated(31)) != nil, "the old limit was 60")
        #expect(selection(repeated(50)) != nil)
        #expect(selection(repeated(51)) == nil)
        #expect(selection(repeated(49) + "hao") == nil, "101 letters")
        #expect(selection(repeated(48) + "hao") != nil, "99 letters")
    }

    @Test(arguments: [" ", "'"])
    func blanksAndApostrophesAreNoLetters(separator: String) throws {
        let value = try #require(selection(repeated(50, by: separator)))
        #expect(value.typed == repeated(50, by: "'"))
        #expect(value.syllables == 50...50)
        #expect(selection(repeated(51, by: separator)) == nil)
    }

    @Test func blanksAroundAreNoLetters() {
        #expect(selection("  " + repeated(50) + "  ") != nil)
        #expect(selection("  " + repeated(51) + "  ") == nil)
    }

    @Test func aHundredLettersReachTheEngineAndMoreMakeNone() {
        let answer = String(repeating: "你", count: 50)
        var made = 0
        let converter = SelectionConverter(makeEngine: {
            made += 1
            return AllAtOnceEngine([answer])
        })
        let config = chineseConfig()
        #expect(converter.chinese(for: repeated(51), config: config) == nil)
        #expect(converter.chinese(for: repeated(51, by: " "), config: config) == nil)
        #expect(converter.chinese(for: "The report looks good to me " + repeated(50), config: config) == nil)
        #expect(made == 0)
        #expect(converter.chinese(for: repeated(50), config: config) == answer)
        #expect(converter.chinese(for: repeated(50, by: " "), config: config) == answer)
        #expect(made == 1)
    }
}

@Suite struct PinyinSelectionWordFormsAcceptanceTests {
    @Test(arguments: ["busier", "tidier", "angrier", "lazier", "hazier", "shinier", "shadier", "tinier",
                      "policemen", "gunmen", "seamen", "linemen", "foremen", "hangmen", "policewomen",
                      "memorise", "legalise", "penalise", "mobilise", "humanise", "capitalise", "minimise", "maximise",
                      "localise", "realise"])
    func aFormThatSplitsIntoSyllablesIsStillEnglish(word: String) {
        #expect(isSyllables(word), "proves nothing: \(word)")
        #expect(isEnglish(word), "\(word)")
        #expect(selection(word) == nil, "\(word)")
        #expect(selection(word.prefix(1).uppercased() + word.dropFirst()) == nil, "\(word), capitalised")
    }

    @Test(arguments: ["he can memorise", "he can name policemen", "busier policemen", "banana gunmen"])
    func wordsThatAreAllEnglishAreNotTaken(text: String) {
        #expect(selection(text) == nil, "\(text)")
    }

    @Test(arguments: ["angriest", "busiest", "tidiest", "laziest", "noisier", "heavier", "firemen", "chairmen", "salesmen",
                      "legalises", "memorises", "penalises", "penalised", "memorised", "humanised",
                      "mobilising", "legalising", "memorising"])
    func aFormThatIsNoPinyinCountsAsEnglishToo(word: String) {
        #expect(isEnglish(word), "\(word)")
        #expect(selection(word) == nil, "\(word)")
    }

    @Test(arguments: ["tamen", "renmen", "baise", "heise", "huise", "caise", "zanmen", "women mingtian",
                      "nimen", "kaimen", "chumen", "bumen", "zhuanmen", "dongmen", "tamen mingtian", "baise heise", "liangshier"])
    func chineseThatMerelyEndsThatWayIsPinyin(text: String) throws {
        let value = try #require(selection(text), "\(text)")
        #expect(value.typed == text.replacingOccurrences(of: " ", with: "'"))
    }

    @Test(arguments: ["tamen", "renmen", "baise", "heise", "huise", "caise", "zanmen", "nimen", "kaimen", "bumen"])
    func chineseThatMerelyEndsThatWayIsNoEnglishWord(word: String) {
        #expect(!isEnglish(word), "\(word)")
    }

    @Test func commonPinyinWinsOverTheForms() {
        for word in PinyinSelection.commonPinyin {
            #expect(!isEnglish(word), "\(word)")
            #expect(selection(word) != nil, "\(word)")
        }
    }
}

@Suite struct SelectionConverterTypingAcceptanceTests {
    @Test(arguments: [("womingtiandao", "womingtiandao", "我明天到"), (" Women mingtian dao ", "women'mingtian'dao", "我们明天到"),
                      ("xi'an", "xi'an", "西安"), ("ni hao ma", "ni'hao'ma", "你好吗")])
    func anEngineThatTakesAllTheLettersGetsThemInOneCall(selected: String, letters: String, chinese: String) throws {
        let engine = AllAtOnceEngine([chinese])
        #expect(convert(selected, with: engine) == chinese)
        #expect(engine.calls.filter { $0.isLetters } == [.typed(letters)], "\(engine.calls)")
        try expectSetUpBeforeAndClearedAfter(engine, "\(selected)")
    }

    @Test(arguments: [("womingtiandao", "womingtiandao", "我明天到"), (" Women mingtian dao ", "women'mingtian'dao", "我们明天到"),
                      ("xi'an", "xi'an", "西安"), ("ni hao ma", "ni'hao'ma", "你好吗")])
    func anEngineThatDoesNotGetsTheSameLettersKeyByKey(selected: String, letters: String, chinese: String) throws {
        let engine = KeyByKeyEngine([chinese])
        #expect(convert(selected, with: engine) == chinese)
        #expect(engine.calls.filter { $0.isLetters } == letters.utf8.map { .key(Int32($0), 0) }, "\(engine.calls)")
        try expectSetUpBeforeAndClearedAfter(engine, "\(selected)")
    }

    @Test(arguments: [[], ["women", "我", "🙂"]])
    func withoutAResultTheEngineIsClearedToo(candidates: [String]) throws {
        let whole = AllAtOnceEngine(candidates), keyed = KeyByKeyEngine(candidates)
        #expect(convert("womingtiandao", with: whole) == nil)
        #expect(convert("womingtiandao", with: keyed) == nil)
        try expectSetUpBeforeAndClearedAfter(whole, "all at once")
        try expectSetUpBeforeAndClearedAfter(keyed, "key by key")
    }

    @Test func eachSelectionIsOneCallOfItsOwn() {
        let engine = AllAtOnceEngine(["你好"])
        let converter = SelectionConverter(makeEngine: { engine })
        #expect(converter.chinese(for: "nihao", config: chineseConfig()) == "你好")
        #expect(converter.chinese(for: "ni hao", config: chineseConfig()) == "你好")
        #expect(engine.calls.filter { $0.isLetters } == [.typed("nihao"), .typed("ni'hao")])
    }
}

@Suite(.serialized) struct SelectionChineseLineBreaksAcceptanceTests {
    private func field(_ selected: String, in document: String) -> FakeHost {
        var config = chineseConfig()
        config.uiLanguage = "en"
        config.commandTrigger = "@"
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = {
            let engine = FakeEngine()
            engine.dictionary["nihao"] = ["你好"]
            return .engine(engine)
        }
        let host = FakeHost(services: services)
        host.document = document
        let range = (document as NSString).range(of: selected)
        host.selection = range.location..<(range.location + range.length)
        host.focus()
        host.composer.setInputMode(.english)
        host.press(FakeHost.at)
        return host
    }

    @Test(arguments: ["nihao\n", "nihao\r\n", "\nnihao", "\r\nnihao", "\nnihao\n", " nihao \n", "nihao\r\n  ", "\n  nihao"])
    func lineBreaksAroundAreTrimmed(text: String) throws {
        let value = try #require(selection(text), "\(text.debugDescription)")
        #expect(value.typed == "nihao", "\(text.debugDescription)")
    }

    @Test(arguments: ["nihao\nma\n", "nihao\r\nma\r\n", "\nnihao\nma", "nihao \n ma", "\n", "\r\n", " \n ", "banana\n", "xian\n"])
    func aLineBreakInTheMiddleOrNoPinyinIsStillNotTaken(text: String) {
        #expect(selection(text) == nil, "\(text.debugDescription)")
    }

    @Test(arguments: [("nihao\n", "你好\n"), ("nihao\r\n", "你好\r\n"), ("\nnihao", "\n你好"), ("\r\nnihao", "\r\n你好"),
                      (" nihao \n", " 你好 \n"), ("\r\n  nihao\n", "\r\n  你好\n")])
    func lineBreaksAroundTheSelectionStay(selected: String, kept: String) {
        let result = PinyinSelection.keepingBlanks(of: selected, around: "你好")
        #expect(result == kept, "\(result.debugDescription)")
    }

    @Test(arguments: [("nihao\n", "a\nnihao\nb", "a\n你好\nb"), ("nihao\r\n", "a\r\nnihao\r\nb", "a\r\n你好\r\nb"),
                      ("\nnihao", "a\nnihao\nb", "a\n你好\nb"), ("  nihao \n", "a\n  nihao \nb", "a\n  你好 \nb")])
    func aWholeLineIsReplacedAndTheLinesStayApart(selected: String, document: String, replaced: String) async {
        await withInterfaceLanguage("en") {
            let host = field(selected, in: document)
            let texts = host.panel?.rows.map(\.text) ?? []
            #expect(texts.first == "Turn into Chinese: 你好", "\(selected.debugDescription): \(texts)")
            guard texts.first == "Turn into Chinese: 你好" else { return }
            host.press(FakeHost.enter)
            #expect(host.settle(timeout: 5) { host.document == replaced }, "\(host.document.debugDescription)")
        }
    }

    @Test(arguments: ["nihao\nma\n", "nihao\r\nma"])
    func twoLinesGetNoRow(selected: String) async {
        await withInterfaceLanguage("en") {
            let host = field(selected, in: selected)
            let texts = host.panel?.rows.map(\.text) ?? []
            #expect(!texts.isEmpty && !texts.contains { $0.hasPrefix("Turn into Chinese") }, "\(texts)")
            #expect(host.document == selected)
        }
    }
}
