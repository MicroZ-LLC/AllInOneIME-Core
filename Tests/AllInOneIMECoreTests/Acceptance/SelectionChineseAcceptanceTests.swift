import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let sentence = "womingtiandao"
private let chinese = "我明天到"
private let english = EnglishDictionary(["women", "name", "banana"])

private func isEnglish(_ word: String) -> Bool { PinyinSelection.isEnglish(word, dictionary: english) }

private func selection(_ text: String) -> PinyinSelection? { PinyinSelection(text, isEnglish: isEnglish) }

private final class RecordingEngine: PinyinEngine {
    enum Call: Equatable {
        case schema(String), ascii(Bool), removed([String]), clear, key(Int32, Int32), take, select, delete, commit
    }

    let base = FakeEngine()
    var calls: [Call] = []
    var forced: [String]?

    init(_ words: [String: [String]] = [sentence: [chinese]]) {
        base.dictionary.merge(words) { $1 }
    }

    var keys: [Int32] { calls.compactMap { if case let .key(code, _) = $0 { code } else { nil } } }
    var isComposing: Bool { snapshot().isComposing }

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
        if let forced, shot.isComposing {
            shot.candidates = forced.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) }
        }
        return shot
    }

    func selectCandidate(onPage index: Int) -> Bool {
        calls.append(.select)
        return base.selectCandidate(onPage: index)
    }

    func deleteCandidate(onPage index: Int) -> Bool {
        calls.append(.delete)
        return base.deleteCandidate(onPage: index)
    }

    func commitComposition() -> String? {
        calls.append(.commit)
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

    func setRemovedCandidates(_ texts: [String]) { calls.append(.removed(texts)) }

    func selectSchema(_ id: String) -> Bool {
        calls.append(.schema(id))
        return true
    }
}

private final class Engines {
    var made: [RecordingEngine] = []
    var words: [String: [String]] = [sentence: [chinese], "nihao": ["你好"], "xian": ["西安"],
                                     "womenmingtiandao": ["我们明天到"], "zhangwei": ["张伟"]]
    var forced: [String]?
    var valid = true

    func make() -> PinyinEngine? {
        let engine = RecordingEngine(words)
        engine.forced = forced
        made.append(engine)
        return engine
    }

    func converter() -> SelectionConverter {
        SelectionConverter(makeEngine: make, isValid: { _ in self.valid }, dictionary: { english })
    }
}

private func chineseConfig() -> Config {
    var config = Config.default
    config.setOrder([Language.chinese, .english])
    config.pinyinScheme = nil
    return config
}

@Suite struct PinyinSelectionAcceptanceTests {
    @Test func lettersTypedInEnglishModeArePinyin() throws {
        let value = try #require(selection(sentence))
        #expect(value.typed == sentence)
        #expect(value.syllables.contains(4))
        #expect(selection("Womingtiandao") == value)
        #expect(try #require(selection("nihao")).typed == "nihao")
    }

    @Test func spacesAndApostrophesSeparatePieces() throws {
        let words = try #require(selection("women mingtian dao"))
        #expect(words.typed == "women'mingtian'dao")
        let xian = try #require(selection("xi'an"))
        #expect(xian.typed == "xi'an")
        #expect(xian.syllables == 2...2)
    }

    @Test func blanksAroundAreTrimmed() throws {
        #expect(try #require(selection(" nihao ")).typed == "nihao")
    }

    @Test func aWholeSelectionThatIsNotAllEnglishGetsAValue() {
        #expect(selection("women mingtian") != nil)
        #expect(selection("zhangwei") != nil)
        #expect(selection("hongshaorou") != nil)
        #expect(selection("name mingtian") != nil)
    }

    @Test(arguments: ["", " ", "   ", "xian", "tuan", "wo", "zhuang", "liang", "a", "ni"])
    func oneSyllableOrNothingIsNotTaken(text: String) {
        #expect(selection(text) == nil, "\(text)")
        #expect(PinyinSelection(text) { _ in false } == nil, "without any English: \(text)")
    }

    @Test(arguments: ["women", "banana", "repute", "shanghai", "name", "like", "Like", "Banana", "he can name", "women name",
                      "make", "sale", "dance", "change", "panda", "fence", "manage", "release", "machine", "papa", "rime",
                      "pinyin", "he", "banana banana", "can he make sale"])
    func englishIsNotTaken(text: String) {
        #expect(selection(text) == nil, "\(text)")
    }

    @Test(arguments: ["nihao!", "nihao?", "nihao.", "nihao,", "nihao。", "nihao2", "ni3hao3", "2nihao", "NIHAO", "niHao",
                      "NiHao", "nIhao", "Li Wei", "ni Hao", "nihao\nma", "nihao\r\nma", "ni\thao", "ni\u{A0}hao",
                      "ni  hao", "'nihao", "nihao'", "xi''an", "ni 'hao", "ni' hao", "ni’hao", "ni-hao", "ni_hao",
                      "ni/hao", "ni.hao", "nihao.com", "(nihao)", "\"nihao\"", "nǐhǎo", "ｎｉｈａｏ", "nihao🙂", "@nihao"])
    func otherCharactersCapitalsOrLinesAreNotTaken(text: String) {
        #expect(selection(text) == nil, "\(text.debugDescription)")
        #expect(PinyinSelection(text) { _ in false } == nil, "without any English: \(text.debugDescription)")
    }

    @Test(arguments: ["womt", "nhao", "nh", "wmtd", "kubectl", "hello world", "nihao xyz", "nihaov", "hm", "ng", "hmm ng",
                      "你好", "nihao你好", "nihao 你好", "1234", "..."])
    func partSyllablesAndOtherScriptsAreNotTaken(text: String) {
        #expect(PinyinSelection(text) { _ in false } == nil, "\(text)")
    }

    @Test func atMostSixtyLetters() {
        #expect(PinyinSelection.maxLetters == 60)
        #expect(selection(String(repeating: "ni", count: 30)) != nil)
        #expect(selection(String(repeating: "ni", count: 31)) == nil)
        #expect(selection(Array(repeating: "ni", count: 30).joined(separator: " ")) != nil, "blanks aren't letters")
        #expect(selection(Array(repeating: "ni", count: 31).joined(separator: " ")) == nil)
        #expect(selection("  " + String(repeating: "ni", count: 30) + "  ") != nil)
    }

    @Test(arguments: ["wode", "nide", "tade", "bushi", "haoma", "shide", "yiding", "haole"])
    func commonPinyinThatTheBigListHasIsStillPinyin(word: String) {
        #expect(!PinyinSelection.isEnglish(word, dictionary: nil), "\(word)")
        #expect(PinyinSelection(word) { PinyinSelection.isEnglish($0, dictionary: nil) } != nil, "\(word)")
    }

    @Test func theCommonPinyinList() {
        let common = PinyinSelection.commonPinyin
        for word in ["wode", "nide", "tade", "bushi", "haoma", "shide", "yiding", "haole"] {
            #expect(common.contains(word), "\(word)")
        }
        for word in ["banana", "repute", "women", "name", "like", "make", "dance", "change", "he", "can"] {
            #expect(!common.contains(word), "\(word)")
        }
        for word in common {
            #expect(PinyinSelection(word) { _ in false } != nil, "not two syllables: \(word)")
        }
    }

    @Test func whatCountsAsEnglish() {
        #expect(PinyinSelection.isEnglish("kubectl", dictionary: nil, known: ["kubectl"]))
        #expect(PinyinSelection.isEnglish("zhangwei", dictionary: nil, known: ["zhangwei"]))
        #expect(PinyinSelection.isEnglish("women", dictionary: english))
        #expect(PinyinSelection.isEnglish("he", dictionary: nil))
        #expect(PinyinSelection.isEnglish("repute", dictionary: nil))
        #expect(PinyinSelection.isEnglish("banana", dictionary: nil))
        #expect(!PinyinSelection.isEnglish("wode", dictionary: nil))
        #expect(!PinyinSelection.isEnglish("womingtiandao", dictionary: nil))
        #expect(!PinyinSelection.isEnglish("zhangwei", dictionary: english))
    }

    @Test func onlyHanOfTheRightLengthIsAccepted() throws {
        let value = try #require(selection(sentence))
        #expect(value.accepts(chinese))
        #expect(value.accepts("我明天倒"))
        for candidate in ["我", "我明到", "我明天到了吗你", "我明天dao", "women", sentence, "🙂🙂🙂🙂", "我明天到。",
                          "我 明天到", "我明天1", "ワタシアシ", ""] {
            #expect(!value.accepts(candidate), "\(candidate)")
        }
    }

    @Test func blanksAroundTheSelectionStay() {
        #expect(PinyinSelection.keepingBlanks(of: " nihao ", around: "你好") == " 你好 ")
        #expect(PinyinSelection.keepingBlanks(of: "nihao", around: "你好") == "你好")
        #expect(PinyinSelection.keepingBlanks(of: "  nihao", around: "你好") == "  你好")
        #expect(PinyinSelection.keepingBlanks(of: "nihao  ", around: "你好") == "你好  ")
        #expect(PinyinSelection.keepingBlanks(of: "ni hao", around: "你好") == "你好")
    }
}

@Suite struct SelectionConverterAcceptanceTests {
    @Test func theSentenceComesBackAndNothingStaysInTheEngine() throws {
        let engines = Engines()
        let converter = engines.converter()
        #expect(converter.chinese(for: sentence, config: chineseConfig()) == chinese)
        let engine = try #require(engines.made.first)
        #expect(!engine.isComposing)
        #expect(engine.takeCommit() == nil)
        #expect(!engine.calls.contains(.select) && !engine.calls.contains(.commit) && !engine.calls.contains(.delete))
    }

    @Test func theEngineIsSetUpBeforeTheFirstLetter() throws {
        let engines = Engines()
        var config = chineseConfig()
        config.removedCandidates = ["窝明天到"]
        #expect(engines.converter().chinese(for: sentence, config: config) == chinese)
        let calls = try #require(engines.made.first).calls
        let first = try #require(calls.firstIndex { if case .key = $0 { true } else { false } })
        let before = calls[..<first]
        #expect(before.contains(.schema(PinyinScheme.full.schema)))
        #expect(before.contains(.ascii(false)) && !calls.contains(.ascii(true)))
        #expect(before.contains(.removed(["窝明天到"])))
        #expect(before.contains(.clear))
        #expect(calls[first...].contains(.clear))
    }

    @Test func onlyTheLettersAndApostrophesAreSent() throws {
        let engines = Engines()
        #expect(engines.converter().chinese(for: " Women mingtian dao ", config: chineseConfig()) == "我们明天到")
        let keys = try #require(engines.made.first).keys
        #expect(String(keys.compactMap { UnicodeScalar(UInt32($0)).map(Character.init) }) == "women'mingtian'dao")
        #expect(!keys.contains(RimeKey.space) && !keys.contains(RimeKey.returnKey) && !keys.contains { (0x30...0x39).contains($0) })
    }

    @Test func theFirstCandidateThatFitsIsTaken() throws {
        let engines = Engines()
        engines.forced = ["women", "我", chinese, "我明天倒"]
        #expect(engines.converter().chinese(for: sentence, config: chineseConfig()) == chinese)
    }

    @Test func noFittingCandidateGivesNothingAndClears() throws {
        let engines = Engines()
        engines.forced = ["我", "women", "🙂"]
        #expect(engines.converter().chinese(for: sentence, config: chineseConfig()) == nil)
        let engine = try #require(engines.made.first)
        #expect(!engine.isComposing)
        #expect(!engine.calls.contains(.select) && !engine.calls.contains(.commit))
    }

    @Test func noEngineIsMadeForAnOrdinarySelection() {
        let engines = Engines()
        let converter = engines.converter()
        for text in ["banana", "hello world", "你好", "xian", "nihao!", "NIHAO", "", "The report looks good to me",
                     String(repeating: "ni", count: 31)] {
            #expect(converter.chinese(for: text, config: chineseConfig()) == nil, "\(text)")
        }
        #expect(engines.made.isEmpty)
    }

    @Test func wordsTheUserTypesAsEnglishAreLeft() {
        let engines = Engines()
        let converter = engines.converter()
        var config = chineseConfig()
        config.englishWords = ["Zhangwei"]
        #expect(converter.chinese(for: "zhangwei", config: config) == nil)
        #expect(engines.made.isEmpty)
        #expect(converter.chinese(for: "zhangwei", config: chineseConfig()) == "张伟")
    }

    @Test func theEngineIsKeptUntilItIsNoLongerValid() {
        let engines = Engines()
        let converter = engines.converter()
        #expect(converter.chinese(for: sentence, config: chineseConfig()) == chinese)
        #expect(converter.chinese(for: "nihao", config: chineseConfig()) == "你好")
        #expect(engines.made.count == 1)
        engines.valid = false
        #expect(converter.chinese(for: sentence, config: chineseConfig()) == chinese)
        #expect(engines.made.count == 2)
    }

    @Test func noEngineToBeHadGivesNothing() {
        let converter = SelectionConverter(makeEngine: { nil }, dictionary: { english })
        #expect(converter.chinese(for: sentence, config: chineseConfig()) == nil)
    }

    @Test func onlyWithChineseAmongTheInputLanguages() {
        let engines = Engines()
        var config = chineseConfig()
        config.setOrder([Language.english])
        #expect(engines.converter().chinese(for: sentence, config: config) == nil)
        #expect(engines.made.isEmpty)
        config.setOrder([Language.english, .chinese])
        #expect(engines.converter().chinese(for: sentence, config: config) == chinese)
    }

    @Test(arguments: PinyinScheme.others)
    fileprivate func onlyWithFullPinyin(scheme: PinyinScheme) {
        let engines = Engines()
        var config = chineseConfig()
        config.pinyinScheme = scheme.setting
        #expect(engines.converter().chinese(for: sentence, config: config) == nil, "\(scheme)")
        #expect(engines.made.isEmpty, "\(scheme)")
    }

    @Test func theEngineBeingTypedWithIsLeftAlone() {
        let typing = RecordingEngine(["nihao": ["你好", "拟好"]])
        for letter in "nihao".utf8 { _ = typing.processKey(Int32(letter), mask: 0) }
        let (input, candidates, calls) = (typing.rawInput, typing.snapshot().candidates.map(\.text), typing.calls)
        #expect(Engines().converter().chinese(for: sentence, config: chineseConfig()) == chinese)
        #expect(typing.rawInput == input && typing.snapshot().candidates.map(\.text) == candidates && typing.calls == calls)
    }
}

private final class Model: AppleModelBackend, @unchecked Sendable {
    let availability = AppleModelAvailability.available
    let contextSize = 4096
    let supportedLanguages: Set<String> = ["en", "zh"]
    private let asked = Locked<[AppleModelRequest]>(initialState: [])

    var requests: [AppleModelRequest] { asked.withLock { $0 } }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        asked.withLock { $0.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(AppleModelSnapshot(text: "OK"))
            continuation.finish()
        }
    }
}

private struct Setup {
    var app = "com.example.editor"
    var terminal = false
    var secure = false
    var passwordField = false
    var chineseMode = false
    var oneEngine = false
    var levelOne: LevelOne?
    var adjust: (inout Config) -> Void = { _ in }
}

private final class Field {
    static let bankApp = "com.example.bank"

    let host: FakeHost
    let model: Model
    let engines: Engines

    init(_ selected: String?, in document: String? = nil, _ setup: Setup = Setup()) {
        var config = chineseConfig()
        config.uiLanguage = "en"
        config.provider = .apple
        config.claudeInBackground = false
        config.commandTrigger = "@"
        config.appProfiles = [Self.bankApp: AppProfile(noAI: true)]
        setup.adjust(&config)
        let (model, engines, fixed) = (Model(), Engines(), config)
        let shared = RecordingEngine(engines.words)
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model),
                                       loadSettings: { fixed })
        services.levelOne = {
            if let answer = setup.levelOne { return answer }
            if setup.oneEngine {
                if engines.made.isEmpty { engines.made.append(shared) }
                return .engine(shared)
            }
            return engines.make().map(LevelOne.engine) ?? .none
        }
        services.englishDictionary = { english }
        host = FakeHost(services: services)
        (self.model, self.engines) = (model, engines)
        (host.app, host.terminal, host.secure, host.passwordField) = (setup.app, setup.terminal, setup.secure, setup.passwordField)
        if let selected {
            let whole = document ?? selected
            host.document = whole
            let range = (whole as NSString).range(of: selected)
            host.selection = range.location..<(range.location + range.length)
        }
        host.focus()
        if !setup.chineseMode { host.composer.setInputMode(.english) }
    }

    @discardableResult
    func magic() -> Field {
        host.press(FakeHost.at)
        return self
    }

    var rows: [PanelModel.Row] { host.panel?.rows ?? [] }
    var texts: [String] { rows.map(\.text) }
    var offered: Bool { texts.contains { $0.hasPrefix("Turn into Chinese") || $0.hasPrefix("转成中文") } }
    var lettersSent: Int { engines.made.reduce(0) { $0 + $1.keys.count } }

    var replacements: [String] {
        host.outputs.compactMap { if case let .replace(text, _) = $0 { text } else { nil } }
    }
}

private let row = "Turn into Chinese: \(chinese)"
private let optionOne = KeyEvent(keyCode: 0x12, characters: "¡", charactersIgnoringModifiers: "1", modifiers: .option)
private let optionSpaceKey = KeyEvent(keyCode: VirtualKey.space, characters: " ", modifiers: .option)

@Suite(.serialized) struct SelectionChineseAcceptanceTests {
    private func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    private func expectReplaced(_ field: Field, _ document: String = chinese, _ way: String) {
        #expect(field.host.settle(timeout: 5) { field.host.document == document }, "\(way): \(field.host.document)")
        #expect(field.host.panel == nil, "\(way): \(field.texts)")
        #expect(field.model.requests.isEmpty, "\(way)")
    }

    @Test func theFirstRowTurnsTheSelectionIntoChineseAboveTodaysRows() async {
        await inEnglish {
            let today = Field("banana").magic().texts
            let field = Field(sentence).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            #expect(Array(field.texts.dropFirst()) == today, "\(field.texts) / \(today)")
            #expect(field.host.panel?.highlighted == 0)
            #expect(field.rows.first?.comment.isEmpty == true)
            #expect(field.rows.first?.action == "replace")
            #expect(field.host.document == sentence, "nothing changes until it is chosen")
        }
    }

    @Test func theRowInChinese() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field(sentence, Setup(adjust: { $0.uiLanguage = "zh-Hans" })).magic()
            #expect(field.texts.first == "转成中文：\(chinese)", "\(field.texts)")
            #expect(field.rows.first?.action == "替换")
        }
    }

    @Test(arguments: [("zh-Hant", "轉成中文：%@", "取代"), ("ja", "中国語に変換：%@", "置き換え"), ("ko", "중국어로 변환: %@", "바꾸기"),
                      ("de", "In Chinesisch umwandeln: %@", "ersetzen"), ("fr", "Convertir en chinois : %@", "remplacer"),
                      ("es", "Convertir a chino: %@", "reemplazar"), ("pt-BR", "Converter para chinês: %@", "substituir")])
    func theCatalogHasBothStrings(language: String, turn: String, replace: String) {
        #expect(CatalogLookupForTests.tables[language]?["Turn into Chinese: %@"] == turn, "\(language)")
        #expect(CatalogLookupForTests.tables[language]?["replace"] == replace, "\(language)")
    }

    @Test(arguments: ["Return", "Tab", "a click", "the action key", "its number"])
    fileprivate func everyWayOfPickingReplacesTheSelection(way: String) async {
        await inEnglish {
            let field = Field(sentence)
            if way == "the action key" { field.host.composer.actionKey = .optionSpace }
            field.magic()
            #expect(field.texts.first == row, "\(field.texts)")
            guard field.texts.first == row else { return }
            switch way {
            case "Return": field.host.press(FakeHost.enter)
            case "Tab": field.host.press(FakeHost.tab)
            case "a click": field.host.send(.pick(0))
            case "the action key": field.host.press(optionSpaceKey)
            default: field.host.press(optionOne)
            }
            expectReplaced(field, chinese, way)
            #expect(field.replacements == [chinese], "\(way): \(field.replacements)")
            #expect(field.host.typedOut.isEmpty, "\(way)")
            #expect(field.host.composer.inputLanguage == .english, "\(way): the input isn't switched")
            #expect(field.engines.made.allSatisfy { !$0.calls.contains(.select) && !$0.calls.contains(.commit) }, "\(way): learns nothing")
        }
    }

    @Test func onlyTheSelectedPartChanges() async {
        await inEnglish {
            let field = Field(sentence, in: "abc \(sentence) xyz").magic()
            #expect(field.texts.first == row, "\(field.texts)")
            field.host.press(FakeHost.enter)
            expectReplaced(field, "abc \(chinese) xyz", "Return")
        }
    }

    @Test func blanksAroundTheSelectionStay() async {
        await inEnglish {
            let field = Field(" nihao ", in: "a: nihao .").magic()
            #expect(field.texts.first == "Turn into Chinese: 你好", "\(field.texts)")
            field.host.press(FakeHost.enter)
            expectReplaced(field, "a: 你好 .", "Return")
        }
    }

    @Test(arguments: ["Esc", "→", "focus lost"])
    fileprivate func leavingTheListLeavesTheText(way: String) async {
        await inEnglish {
            let field = Field(sentence).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            switch way {
            case "Esc": field.host.press(FakeHost.escape)
            case "→": field.host.press(FakeHost.right)
            default: field.host.send(.blur)
            }
            #expect(field.host.document == sentence, "\(way): \(field.host.document)")
            #expect(field.replacements.isEmpty, "\(way)")
        }
    }

    @Test func somethingTypedTakesTheRowAwayAndDeletingItBringsItBack() async {
        await inEnglish {
            let field = Field(sentence).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            field.host.type("f")
            #expect(!field.offered, "\(field.texts)")
            field.host.press(KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}"))
            #expect(field.texts.first == row && field.host.panel?.highlighted == 0, "\(field.texts)")
        }
    }

    @Test func anAppWithoutAIKeepsItsRowsBelow() async {
        await inEnglish {
            let setup = Setup(app: Field.bankApp)
            let today = Field("banana", setup).magic().texts
            let field = Field(sentence, setup).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            #expect(!today.isEmpty)
            #expect(Array(field.texts.dropFirst()) == Array(today.prefix(max(0, field.texts.count - 1))), "\(field.texts) / \(today)")
            #expect(field.host.panel?.highlighted == 0)
            field.host.press(FakeHost.enter)
            expectReplaced(field, chinese, "no AI")
        }
    }

    private func pendingField(_ selected: String) -> Field {
        let field = Field(selected)
        field.host.selectionReadsWait = true
        var told = field.host.context
        told.selection = nil
        told.selectionFollows = true
        field.host.press(FakeHost.at, with: told)
        return field
    }

    @Test func aSelectionToldAfterTheKeyPutsTheRowFirstOnceItArrives() async {
        await inEnglish {
            let field = pendingField(sentence)
            #expect(field.host.composer.selectionPending && !field.offered, "\(field.texts)")
            field.host.answerFieldReads()
            #expect(field.host.settle(timeout: 5) { field.texts.first == row }, "\(field.texts)")
            #expect(field.host.panel?.highlighted == 0)
        }
    }

    @Test func returnPressedBeforeTheSelectionArrivesReplacesOnceItHas() async {
        await inEnglish {
            let field = pendingField(sentence)
            #expect(field.host.composer.selectionPending)
            field.host.press(FakeHost.enter)
            #expect(field.host.document == sentence && field.replacements.isEmpty, "\(field.host.document)")
            field.host.answerFieldReads()
            expectReplaced(field, chinese, "parked Return")
        }
    }

    @Test(arguments: ["a secure field", "a password field", "a terminal", "a password manager", "the selection not used",
                      "Chinese not an input language", "Shuangpin", "Zhuyin", "no Chinese pack", "Rime still starting"])
    fileprivate func noRowAndNothingConverted(place: String) async {
        await inEnglish {
            var setup = Setup()
            switch place {
            case "a secure field": setup.secure = true
            case "a password field": setup.passwordField = true
            case "a terminal": (setup.app, setup.terminal) = ("com.apple.Terminal", true)
            case "a password manager": setup.app = "com.1password.1password"
            case "the selection not used": setup.adjust = { $0.useSelection = false }
            case "Chinese not an input language": setup.adjust = { $0.setOrder([Language.english]) }
            case "Shuangpin": setup.adjust = { $0.pinyinScheme = PinyinScheme.xiaohe.setting }
            case "Zhuyin": setup.adjust = { $0.pinyinScheme = PinyinScheme.zhuyin.setting }
            case "no Chinese pack": setup.levelOne = LevelOne.none
            default: setup.levelOne = .starting
            }
            let field = Field(sentence, setup).magic()
            #expect(!field.offered, "\(place): \(field.texts)")
            #expect(field.lettersSent == 0, "\(place): \(field.lettersSent)")
            #expect(field.engines.made.count <= 1, "\(place): no second engine")
            #expect(field.host.document.contains(sentence), "\(place): \(field.host.document)")
        }
    }

    @Test(arguments: ["banana", "women", "shanghai", "repute", "he can name", "xian", "nihao!", "nihao2", "NIHAO", "Li Wei",
                      "nihao\nma", "womt", "The report looks good to me", "这个方案我觉得还可以"])
    fileprivate func otherSelectionsGetNoRowAndNoEngine(selected: String) async {
        await inEnglish {
            let field = Field(selected).magic()
            #expect(!field.offered, "\(selected): \(field.texts)")
            #expect(field.lettersSent == 0, "\(selected)")
            #expect(field.engines.made.count <= 1, "\(selected): no second engine")
            #expect(field.host.document == selected)
        }
    }

    @Test func anOrdinarySelectionKeepsExactlyTodaysList() async {
        await inEnglish {
            let field = Field("banana").magic()
            #expect(field.texts == ["Translate", "Improve", "Ask AI"], "\(field.texts)")
            #expect(field.host.panel?.highlighted == 0)
            #expect(field.replacements.isEmpty && field.host.document == "banana")
        }
    }

    @Test func nothingSelectedHasNoRow() async {
        await inEnglish {
            let field = Field(nil)
            field.host.type(sentence)
            field.magic()
            #expect(!field.offered && field.engines.made.count <= 1, "\(field.texts)")
        }
    }

    @Test func typeResultsOutStillReplacesAtOnce() async {
        await inEnglish {
            let field = Field(sentence, Setup(adjust: { $0.typeOut = true })).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            field.host.press(FakeHost.enter)
            expectReplaced(field, chinese, "type results out")
            #expect(field.replacements == [chinese] && field.host.typedOut.isEmpty)
            #expect(!field.host.outputs.contains { if case .typeOut = $0 { true } else { false } })
        }
    }

    @Test func theEngineInUseIsNeverUsedForIt() async {
        await inEnglish {
            for chineseMode in [false, true] {
                let field = Field(sentence, Setup(chineseMode: chineseMode, oneEngine: true)).magic()
                #expect(!field.offered, "\(chineseMode): \(field.texts)")
                #expect(field.lettersSent == 0, "\(chineseMode)")
            }
        }
    }

    @Test func inChineseModeTheRowComesFromASecondEngine() async {
        await inEnglish {
            let field = Field(sentence, Setup(chineseMode: true)).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            #expect(field.engines.made.count == 2)
            #expect(field.engines.made.first?.keys.isEmpty == true, "the typing engine received no letter")
        }
    }

    @Test func wordsLearnedSinceAreUsedWhenTheListOpensAgain() async {
        await inEnglish {
            let field = Field(sentence).magic()
            #expect(field.texts.first == row, "\(field.texts)")
            guard field.texts.first == row else { return }
            field.host.press(FakeHost.escape)
            for engine in field.engines.made { engine.base.dictionary[sentence] = ["我明天倒"] }
            field.host.selection = 0..<(sentence as NSString).length
            field.magic()
            #expect(field.texts.first == "Turn into Chinese: 我明天倒", "\(field.texts)")
        }
    }
}
