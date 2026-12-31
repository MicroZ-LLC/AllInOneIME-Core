import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let words = [
    "yijing": ["一经", "已经", "易经", "意境"], "fangan": ["方案", "反感"], "yinhang": ["银行"], "yinxing": ["隐形", "银杏"],
    "pingfan": ["平凡", "平反"], "pinfan": ["频繁"], "de": ["的", "得", "地"], "di": ["地", "底"],
    "lin": ["林", "临"], "xiao": ["小", "西", "晓", "筱"], "xian": ["先", "西"],
]

private final class Field {
    let host: FakeHost
    var engines: [FakeEngine] = []

    init(_ selected: String, in document: String? = nil, scheme: String? = nil, on: Bool = true, readLater: Bool = false) {
        var config = Config.default
        config.setTrial(.reselect, on: on)
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = scheme
        config.uiLanguage = "zh-Hans"
        config.commandTrigger = "@"
        let fixed = config
        var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }), loadSettings: { fixed })
        var made: (FakeEngine) -> Void = { _ in }
        services.levelOne = {
            let engine = FakeEngine()
            engine.dictionary = words
            made(engine)
            return .engine(engine)
        }
        host = FakeHost(services: services)
        made = { [weak self] in self?.engines.append($0) }
        host.document = document ?? selected
        let range = (host.document as NSString).range(of: selected)
        host.selection = range.location..<(range.location + range.length)
        host.focus()
        guard readLater else {
            host.press(FakeHost.at)
            return
        }
        host.selectionReadsWait = true
        var told = host.context
        (told.selection, told.selectionFollows, told.beforeCaret) = (nil, true, .unknown)
        host.press(FakeHost.at, with: told)
    }

    var texts: [String] { host.composer.oneAtRows.map { action in
        switch action {
        case let .reselect(.homophone(found)): found.text
        case let .reselect(.piece(_, word)): "[\(word)]"
        case let .reselect(.putBack(text)): "=\(text)"
        default: action.id
        }
    } }

    func choose(_ text: String) {
        guard let index = texts.firstIndex(of: text) else {
            Issue.record("no \(text) in \(texts)")
            return
        }
        for _ in 0..<index { host.press(FakeHost.down) }
        host.press(FakeHost.enter)
    }
}

@Suite(.serialized) struct ReselectTests {
    @Test func aShortWordOffersItsHomophonesFirst() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("一经", in: "我一经看过了")
            #expect(Array(field.texts.prefix(3)) == ["已经", "易经", "意境"], "\(field.texts)")
            #expect(field.texts.suffix(2) == ["moreHomophones", "reselectCharacters"] && field.texts.contains("write:question"), "\(field.texts)")
            field.host.press(FakeHost.enter)
            #expect(field.host.document == "我已经看过了")
        }
    }

    @Test func returnBeforeTheListIsReadReplacesNothingUnseen() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("一经", readLater: true)
            #expect(field.host.composer.selectionPending)
            field.host.press(FakeHost.enter)
            field.host.answerFieldReads()
            #expect(field.host.document == "一经" && field.texts.first == "已经", "\(field.host.document) \(field.texts)")
            #expect(field.host.composer.phase == .drafting && field.host.panel != nil)
            field.host.press(FakeHost.enter)
            #expect(field.host.document == "已经")
        }
    }

    @Test func aWordFoundByANearSoundShowsItsOwnReading() {
        #expect(Homophone(text: "一斤", spelling: ["yi", "jing"]).shownSpelling == "yi jin")
        #expect(Homophone(text: "凌霄", spelling: ["lin", "xiao"]).shownSpelling == "ling xiao")
        #expect(Homophone(text: "银行", spelling: ["yin", "hang"]).shownSpelling == "yin hang")
        #expect(Homophone(text: "已经", spelling: ["yi", "jing"]).shownSpelling == "yi jing")
    }

    @Test func aWordWithTwoReadingsListsBoth() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("音行")
            #expect(Set(field.texts.prefix(3)) == ["银行", "隐形", "银杏"], "\(field.texts)")
        }
    }

    @Test func theReadingThatGivesTheSelectedWordComesFirst() async {
        await withInterfaceLanguage("zh-Hans") {
            #expect(Field("的").texts.first == "得")
        }
    }

    @Test func aMistypedNasalIsUnderMore() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("平凡")
            #expect(!field.texts.contains("频繁"))
            field.choose("moreHomophones")
            #expect(field.texts == ["平反", "频繁"], "\(field.texts)")
            field.choose("频繁")
            #expect(field.host.document == "频繁")
        }
    }

    #if canImport(Darwin)
    @Test func aSentencePutsReselectLastAndChangesSeveralWordsAtOnce() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("我一经看过了，方按明天发你。")
            #expect(field.texts.last == "reselectWords" && field.texts.count > 1, "\(field.texts)")
            field.choose("reselectWords")
            #expect(field.texts.contains("[一经]"), "\(field.texts)")
            field.choose("[一经]")
            field.choose("已经")
            #expect(field.host.document == "我一经看过了，方按明天发你。")
            #expect(field.texts.first == "=我已经看过了，方按明天发你。", "\(field.texts)")
            field.choose("[方按]")
            field.choose("方案")
            field.host.press(FakeHost.enter)
            #expect(field.host.document == "我已经看过了，方案明天发你。")
        }
    }
    #endif

    @Test func aSentenceIsPickedPieceByPiece() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("一经，方按，你好吗")
            #expect(field.texts.last == "reselectWords" && field.texts.count > 1, "\(field.texts)")
            field.choose("reselectWords")
            field.choose("[一经]")
            field.choose("已经")
            #expect(field.host.document == "一经，方按，你好吗")
            field.choose("[方按]")
            field.choose("方案")
            #expect(field.texts.first == "=已经，方案，你好吗", "\(field.texts)")
            field.host.press(FakeHost.enter)
            #expect(field.host.document == "已经，方案，你好吗")
        }
    }

    @Test func escapeGoesBackOneStepThenLeavesTheText() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("一经")
            field.choose("moreHomophones")
            field.host.press(FakeHost.escape)
            #expect(field.texts.contains("moreHomophones"))
            field.host.press(FakeHost.escape)
            #expect(field.host.document == "一经" && field.host.panel == nil)
        }
    }

    @Test(arguments: ["banana", "hello 123", "，。"])
    func otherTextGetsNoReselect(text: String) async {
        await withInterfaceLanguage("zh-Hans") {
            #expect(!Field(text).host.composer.oneAtRows.contains { if case .reselect = $0 { true } else { false } })
        }
    }

    @Test(arguments: ["一经", "的", "林晓", "我一经看过了，方按明天发你。"])
    func offIsTheDefaultAndNothingIsListedOrLookedUp(text: String) async {
        #expect(!Config.default.tries(.reselect))
        await withInterfaceLanguage("zh-Hans") {
            let field = Field(text, on: false)
            #expect(!field.host.composer.oneAtRows.contains { if case .reselect = $0 { true } else { false } }, "\(field.texts)")
            #expect(field.engines.count <= 1 && field.engines.allSatisfy(\.keys.isEmpty), "no second engine, no letter")
            field.host.press(FakeHost.escape)
            #expect(field.host.document == text && field.host.panel == nil, "Esc closes the list at once")
        }
    }

    @Test func onlyWithFullPinyin() async {
        await withInterfaceLanguage("zh-Hans") {
            #expect(!Field("一经", scheme: PinyinScheme.xiaohe.setting).texts.contains("已经"))
        }
    }

    @Test func aNameTheDictionaryLacksIsChangedByCharacterAndLearnedWhole() async {
        await withInterfaceLanguage("zh-Hans") {
            let field = Field("林晓")
            var learned: [Homophone] = []
            field.host.composer.reselection.learn = { learned = $0 }
            field.choose("reselectCharacters")
            field.choose("[晓]")
            #expect(field.texts.prefix(2) == ["小", "筱"], "\(field.texts)")
            field.choose("筱")
            field.choose("=林筱")
            #expect(field.host.document == "林筱")
            #expect(learned == [Homophone(text: "林筱", spelling: ["lin", "xiao"])])
        }
    }

    @Test func aNameTheDictionaryLacksIsPickedCharacterByCharacterToLearnIt() {
        let engine = Learning()
        var config = Config.default
        config.setOrder([Language.chinese])
        config.pinyinScheme = nil
        SelectionConverter(makeEngine: { engine }).learn([Homophone(text: "林筱", spelling: ["lin", "xiao"])], config: config)
        #expect(engine.chosen == [0, 3])
        #expect(!engine.snapshot().isComposing)
    }

    @Test func aSyllableReadAsTwoDoesNotFit() {
        #expect(HanReadings.fits("临校", ["lin", "xiao"]) && HanReadings.fits("银行", ["yin", "hang"]))
        for wrong in ["林下", "磷虾", "林夕", "林"] { #expect(!HanReadings.fits(wrong, ["lin", "xiao"]), "\(wrong)") }
        #expect(!HanReadings.fits("西", ["xian"]) && HanReadings.fits("先", ["xian"]))
    }

    @Test func thePickIsLearnedByChoosingItInTheEngine() {
        let engine = Learning()
        let converter = SelectionConverter(makeEngine: { engine })
        var config = Config.default
        config.setOrder([Language.chinese])
        config.pinyinScheme = nil
        converter.learn([Homophone(text: "易经", spelling: ["yi", "jing"])], config: config)
        #expect(engine.chosen == [2])
        #expect(!engine.snapshot().isComposing && engine.takeCommit() == nil)
    }

    @Test func piecesPutTogetherGiveTheTextBack() {
        for text in ["我一经看过了，方按明天发你。", "  你好 world, 我们走吧\n", "他最近平凡换工作"] {
            #expect(HanSelection.pieces(of: text).joined() == text)
        }
    }

    @Test func everyHeteronymReadingIsASyllable() {
        for (scalar, readings) in HanReadings.heteronyms {
            #expect(readings.allSatisfy(Pinyin.syllables.contains), "\(scalar) \(readings)")
        }
    }
}

private final class Learning: PinyinEngine {
    let base = FakeEngine()
    var chosen: [Int] = []

    init() { base.dictionary = words }

    var rawInput: String { base.rawInput }
    func processKey(_ keycode: Int32, mask: Int32) -> Bool { base.processKey(keycode, mask: mask) }
    func takeCommit() -> String? { base.takeCommit() }
    func snapshot() -> EngineSnapshot { base.snapshot() }
    func commitComposition() -> String? { base.commitComposition() }
    func clearComposition() { base.clearComposition() }
    func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }

    func selectCandidate(onPage index: Int) -> Bool {
        chosen.append(index)
        return base.selectCandidate(onPage: index)
    }
}
