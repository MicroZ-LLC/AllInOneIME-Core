import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private final class Review076ShapeEngine: PinyinEngine {
    let base = FakeEngine()

    init() {
        base.dictionary = [
            "yu": ["与", "于", "鱼"], "yu`": ["与", "于", "鱼"], "yu`d": ["鱼", "浴"],
            "yuzu": ["柚子", "鱼族"], "yuzu`": ["柚子", "鱼族"],
        ]
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard keycode == 0x60, mask == 0, !base.input.isEmpty else { return base.processKey(keycode, mask: mask) }
        base.keys.append((keycode, mask))
        base.input.append("`")
        base.highlighted = 0
        return true
    }

    func takeCommit() -> String? { base.takeCommit() }
    func snapshot() -> EngineSnapshot { base.snapshot() }
    func selectCandidate(onPage index: Int) -> Bool { base.selectCandidate(onPage: index) }
    func commitComposition() -> String? { base.commitComposition() }
    var rawInput: String { base.rawInput }
    func clearComposition() { base.clearComposition() }
    func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
}

private final class Review076Settings: @unchecked Sendable {
    private let lock = NSLock()
    private var config: Config
    init(_ config: Config) { self.config = config }
    var current: Config { lock.withLock { config } }
    func change(_ body: (inout Config) -> Void) { lock.withLock { body(&config) } }
}

@Suite("0.7.6 review: right Option for shape codes", .serialized)
struct Review076OptionTapTests {
    private func host(_ settings: Review076Settings? = nil, engine: PinyinEngine? = nil) -> (FakeHost, Review076ShapeEngine) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.shapeCode = "moqi"
        config.actionKey = .optionSpace
        config.candidateLayout = .vertical
        let fixed = config
        let pinyin = Review076ShapeEngine()
        let levelOne: PinyinEngine = engine ?? pinyin
        var services = SessionServices(loadSettings: { settings?.current ?? fixed })
        services.levelOne = { .engine(levelOne) }
        let host = FakeHost(services: services)
        host.focus()
        return (host, pinyin)
    }

    private static func change(_ side: Key.Side, down: Bool, at time: Double) -> ModifierChange {
        ModifierChange(key: .modifier(.option, side), modifiers: down ? [.option, Modifiers.side(side, of: .option)] : [],
                       timestamp: time)
    }

    private func tap(_ host: FakeHost, at time: Double) {
        host.modifiers(Self.change(.right, down: true, at: time))
        host.modifiers(Self.change(.right, down: false, at: time + 0.1))
    }

    @Test func aTapWithAnEnglishWordHighlightedKeepsThePinyin() {
        let pinyin = Review076ShapeEngine()
        let mixed = EnglishWordsEngine(base: pinyin, dictionary: EnglishDictionary([]), words: ["Yuzu"])
        let (host, _) = host(engine: mixed)
        host.type("yuzu")
        host.press(FakeHost.down)
        let rows = host.panel?.rows.map(\.text) ?? []
        #expect(rows.contains("Yuzu"), "the English word is on the page: \(rows)")
        let state = host.composer.engineState
        #expect(state.candidates.indices.contains(state.highlighted) && state.candidates[state.highlighted].text == "Yuzu",
                "the English word is highlighted: \(state)")
        tap(host, at: 1)
        #expect(host.document.isEmpty, "the tap put \"\(host.document)\" into the field")
        #expect(pinyin.rawInput == "yuzu`", "the pinyin typed is \"\(pinyin.rawInput)\", not \"yuzu`\"")
        #expect(host.composer.engineState.isComposing, "nothing is composed any more")
    }

    @Test func aLongHoldToldDownAgainIsNoTap() {
        let (host, pinyin) = host()
        host.type("yu")
        host.modifiers(Self.change(.right, down: true, at: 10))
        host.modifiers(Self.change(.right, down: true, at: 12))
        host.modifiers(Self.change(.right, down: true, at: 14))
        host.modifiers(Self.change(.right, down: false, at: 14.1))
        #expect(pinyin.rawInput == "yu", "a hold of 4.1 s typed \"`\": the pinyin is \"\(pinyin.rawInput)\"")
    }

    @Test func aTapToldDownTwiceIsStillATap() {
        let (host, pinyin) = host()
        host.type("yu")
        host.modifiers(Self.change(.right, down: true, at: 20))
        host.modifiers(Self.change(.right, down: true, at: 20.02))
        host.modifiers(Self.change(.right, down: false, at: 20.1))
        #expect(pinyin.rawInput == "yu`", "the tap typed nothing: the pinyin is \"\(pinyin.rawInput)\"")
    }

    @Test func aTapUnderClipboardHistoryLeavesThePinyinBehindIt() {
        let (host, pinyin) = host()
        host.clipboardNow = Date(timeIntervalSince1970: 1_800_000_000)
        host.clipboardHistory = [ClipboardHistoryItem(text: "copied", copiedAt: host.clipboardNow - 60)]
        host.clipboard = .text("copied")
        host.keepClipboardHistory()
        host.type("@yu")
        host.press(FakeHost.controlV)
        guard host.session.clipboardShown, pinyin.rawInput == "yu" else {
            Issue.record("⌃V with \"@\" and pinyin typed didn't show clipboard history over it (pinyin \"\(pinyin.rawInput)\"): nothing to look at")
            return
        }
        tap(host, at: 30)
        #expect(host.session.clipboardShown, "the tap closed clipboard history")
        #expect(pinyin.rawInput == "yu", "under clipboard history the tap made the pinyin \"\(pinyin.rawInput)\"")
    }

    @Test func aTapAfterAReleaseLostToSecureInputIsATap() {
        let (host, pinyin) = host()
        host.type("yu")
        host.modifiers(Self.change(.right, down: true, at: 40))
        host.secure = true
        host.modifiers(Self.change(.right, down: false, at: 40.1))
        host.secure = false
        guard pinyin.rawInput == "yu" else {
            Issue.record("the release told with secure input on changed the pinyin (\"\(pinyin.rawInput)\"): not the case the finding is about")
            return
        }
        tap(host, at: 50)
        #expect(pinyin.rawInput == "yu`", "the first tap after a lost release typed nothing: the pinyin is \"\(pinyin.rawInput)\"")
    }

    @Test func aTapAfterTheFieldWasLeftWithTheKeyDownIsATap() {
        let (host, pinyin) = host()
        host.modifiers(Self.change(.right, down: true, at: 60))
        host.send(.blur)
        host.focus()
        host.type("yu")
        tap(host, at: 70)
        #expect(pinyin.rawInput == "yu`", "the pinyin is \"\(pinyin.rawInput)\"")
    }

    @Test func shapeCodesTurnedOffElsewhereStopTheTapWithoutAChangeOfFocus() {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.shapeCode = "moqi"
        config.actionKey = .optionSpace
        let settings = Review076Settings(config)
        let (host, pinyin) = host(settings)
        host.type("yu")
        settings.change { $0.shapeCode = nil }
        tap(host, at: 80)
        #expect(pinyin.rawInput == "yu", "shape codes are off, and the tap typed \"`\": \"\(pinyin.rawInput)\"")
    }

    @Test func shapeCodesTurnedOnElsewhereMakeTheTapWorkWithoutAChangeOfFocus() {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.shapeCode = nil
        config.actionKey = .optionSpace
        let settings = Review076Settings(config)
        let (host, pinyin) = host(settings)
        host.type("yu")
        settings.change { $0.shapeCode = "moqi" }
        tap(host, at: 90)
        #expect(pinyin.rawInput == "yu`", "shape codes are on, and the tap typed nothing: \"\(pinyin.rawInput)\"")
    }
}
