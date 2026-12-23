import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private let stopped = "Stopped adding spaces between Chinese and English"
private let magicChord = KeyShortcut(keyCode: VirtualKey.space, modifiers: .option, name: "⌥Space")

private final class Desk {
    final class World: @unchecked Sendable {
        var config = Config.default
    }

    let world = World()
    let learned: LearnedStore
    let clock = Uptime()
    let host: FakeHost

    init(on: Bool, typeOut: Bool = false) {
        world.config.typeOut = typeOut
        world.config.uiLanguage = "en"
        world.config.inputLanguages = [.chinese, .english]
        world.config.defaultInput = .chinese
        world.config.provider = .apple
        world.config.autocomplete = true
        world.config.magicChord = magicChord
        world.config.customCommands = [CustomCommand(name: "praise", type: .snippet, text: "很好。"),
                                       CustomCommand(name: "stop", type: .snippet, text: "{selection}。")]
        let file = TestScratch.temporary("mixed-spacing-inserts-\(UUID().uuidString).json")
        learned = LearnedStore(file: file, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        if on { for _ in 0..<MixedSpacingHabit.toStart { learned.mixedSpacing(.spacedByUser) } }
        let engine = FakeEngine()
        engine.dictionary = ["women": ["我们"], "yong": ["用"], "de": ["的"], "bedrock": ["Bedrock"]]
        let world = world, clock = clock
        let model = ContinuingModel { _ in "很好。" }
        var services = SessionServices(converter: Converter(loadConfig: { world.config }, appleModel: model),
                                       loadSettings: { world.config })
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.pointerUsedWithin = { _ in false }
        services.autocomplete = AutocompleteStore()
        services.englishDictionary = { EnglishDictionary([]) }
        services.learned = learned
        host = FakeHost(services: services)
        host.app = AutoLanguageApps.chat
        host.appTypesKeys = true
        host.keepClipboardHistory()
        host.focus()
    }

    var document: String { host.document }

    func pick(_ pinyin: String...) {
        for word in pinyin { host.type(word + " ") }
    }

    func backspace(_ times: Int = 1, _ modifiers: Modifiers = []) {
        let key = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: modifiers)
        for _ in 0..<times where !host.press(key) && modifiers.isEmpty {
            host.document = String(host.document.dropLast())
        }
    }

    func click() {
        host.send(.pointerDown)
        host.document = ""
    }

    func openHistory(_ text: String) {
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboardHistory = [ClipboardHistoryItem(text: text, copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        #expect(host.press(FakeHost.controlV))
    }

    func suggestionShown() {
        clock.advance(2)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        host.settle(timeout: 10) { self.host.ghost != nil }
        #expect(host.ghost == "很好。", "the control: a suggestion is up")
        clock.advance(0.5)
    }

    func command(_ name: String) {
        #expect(host.press(KeyEvent(keyCode: magicChord.keyCode, characters: " ", modifiers: magicChord.modifiers)))
        host.type(name)
        host.press(FakeHost.enter)
    }

    func saidStopped() -> Int {
        host.outputs.filter { $0 == .notice(stopped) }.count
    }
}

private enum OtherWay: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case optionBackspace, commandBackspace, controlBackspace, selectionTypedOver
    case historyAddress, historySentence, autocomplete, replacedSelection, typedOut

    var testDescription: String { rawValue }

    var left: String {
        switch self {
        case .optionBackspace, .commandBackspace, .controlBackspace, .selectionTypedOver: ""
        case .historyAddress: "我们用https://a.com/"
        case .historySentence: "我们用你好。"
        case .autocomplete, .typedOut: "我们用很好。"
        case .replacedSelection: "我们用。"
        }
    }

    func act(_ desk: Desk) {
        switch self {
        case .optionBackspace, .commandBackspace, .controlBackspace:
            desk.backspace(1, self == .optionBackspace ? .option : self == .commandBackspace ? .command : .control)
            desk.host.document = ""
        case .selectionTypedOver:
            desk.host.readsWhatIsWanted = true
            desk.host.selection = 0..<desk.document.utf16.count
        case .historyAddress, .historySentence:
            desk.openHistory(self == .historyAddress ? "https://a.com/" : "你好。")
            #expect(desk.host.press(FakeHost.enter))
        case .autocomplete:
            desk.suggestionShown()
            #expect(desk.host.press(FakeHost.tab))
        case .replacedSelection:
            desk.host.selection = 2..<3
            desk.command("stop")
            #expect(desk.host.outputs.contains { if case .replace = $0 { true } else { false } }, "the control: replaced")
        case .typedOut:
            desk.command("praise")
            #expect(desk.host.typedOut.last == "很好。", "the control: typed out")
        }
    }
}

@Suite("Spaces between Chinese and English: text put in another way", .serialized)
struct MixedSpacingOtherInsertsAcceptanceTests {
    @Test(arguments: OtherWay.allCases)
    private func noSpaceIsAddedAfterIt(_ way: OtherWay) {
        let desk = Desk(on: true, typeOut: way == .typedOut)
        desk.pick("women", "yong")
        way.act(desk)
        if way != .selectionTypedOver { #expect(desk.document == way.left, "the control: what it leaves") }
        desk.pick("bedrock")
        #expect(desk.document == way.left + "Bedrock")
        desk.pick("de")
        #expect(desk.document == way.left + "Bedrock 的", "our own word is known again")
    }

    @Test(arguments: OtherWay.allCases)
    private func noUnspacedEdgeIsLearnedFromIt(_ way: OtherWay) {
        let desk = Desk(on: false, typeOut: way == .typedOut)
        for _ in 1..<MixedSpacingHabit.toStart { typedSpaceEdge(desk) }
        desk.pick("women", "yong")
        way.act(desk)
        desk.pick("bedrock")
        desk.click()
        #expect(!desk.learned.spacesMixedText, "the control")
        typedSpaceEdge(desk)
        #expect(desk.learned.spacesMixedText, "the edge after it was unknown: the count stays")
    }

    @Test(arguments: OtherWay.allCases)
    private func noSpacedEdgeIsLearnedFromIt(_ way: OtherWay) {
        let desk = Desk(on: false, typeOut: way == .typedOut)
        for _ in 1...MixedSpacingHabit.toStart {
            desk.pick("women", "yong")
            way.act(desk)
            desk.host.type(" ")
            desk.pick("bedrock")
            desk.click()
        }
        #expect(!desk.learned.spacesMixedText)
    }

    private func typedSpaceEdge(_ desk: Desk) {
        desk.pick("women", "yong")
        desk.host.type(" ")
        desk.pick("bedrock")
        desk.click()
    }

    @Test func aPlainBackspaceStillKnowsWhatIsLeft() {
        let desk = Desk(on: true)
        desk.pick("women", "yong")
        desk.backspace()
        desk.pick("bedrock")
        #expect(desk.document == "我们 Bedrock")
    }

    @Test func aHistoryListClosedWithoutAPickChangesNothing() {
        let desk = Desk(on: true)
        desk.pick("women", "yong")
        desk.openHistory("https://a.com/")
        #expect(desk.host.press(FakeHost.escape))
        desk.pick("bedrock")
        #expect(desk.document == "我们用 Bedrock")
    }

    @Test func aSuggestionNotTakenChangesNothing() {
        let desk = Desk(on: true)
        desk.pick("women", "yong")
        desk.suggestionShown()
        desk.host.press(FakeHost.escape)
        desk.pick("bedrock")
        #expect(desk.document == "我们用 Bedrock")
    }

    @Test(arguments: [1, 2, 3])
    func deletingOurSpaceAndRewritingWithoutAnEdgeIsNoRefusal(_ kind: Int) {
        let desk = Desk(on: true)
        for round in 1...2 {
            if kind == 3 {
                desk.pick("bedrock", "de")
                #expect(desk.document == "Bedrock 的", "round \(round)")
                desk.backspace(2)
                desk.host.type(",")
                #expect(desk.document == "Bedrock，", "round \(round)")
            } else {
                desk.pick("women", "bedrock")
                #expect(desk.document == "我们 Bedrock", "round \(round)")
                desk.backspace("Bedrock".count + kind - 1 + 1)
                #expect(desk.document == String("我们".dropLast(kind - 1)), "round \(round)")
                desk.pick("yong")
            }
            desk.click()
        }
        #expect(desk.learned.spacesMixedText && desk.saidStopped() == 0)
        desk.pick("women", "bedrock")
        #expect(desk.document == "我们 Bedrock", "still on")
    }

    @Test func deletingOurSpaceAndPickingAWordAtTheSameEdgeIsARefusal() {
        let desk = Desk(on: true)
        for round in 1...2 {
            desk.pick("women", "bedrock")
            #expect(desk.document == "我们 Bedrock", "round \(round)")
            desk.backspace("Bedrock".count + 1)
            desk.pick("bedrock")
            #expect(desk.document == "我们Bedrock", "round \(round): no second space")
            #expect(desk.saidStopped() == (round == 2 ? 1 : 0), "round \(round)")
            desk.click()
        }
        #expect(!desk.learned.spacesMixedText)
    }
}
