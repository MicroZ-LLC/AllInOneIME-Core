import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(MacTerms())
struct PinyinCaretAcceptanceTests {
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let right = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")
    static let optionLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .option)
    static let optionRight = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .option)
    static let commandLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .command)
    static let commandRight = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .command)
    static let home = KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}")
    static let end = KeyEvent(keyCode: VirtualKey.end, characters: "\u{F72B}")
    static let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)

    func pinyin(horizontal: Bool) -> (Composer, FakeEngine) {
        let engine = FakeEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.horizontalCandidates = horizontal
        for character in "nihao" { _ = composer.handleKeyDown(k(String(character))) }
        engine.keys = []
        return (composer, engine)
    }

    func caretKeys(_ engine: FakeEngine) -> [Int32] {
        engine.keys.map(\.keycode).filter { $0 == RimeKey.left || $0 == RimeKey.right }
    }

    func pressTaken(_ composer: Composer, _ key: KeyEvent, _ what: String) {
        let response = composer.handleKeyDown(key)
        #expect(response.handled, "\(what): taken, not the app's")
        #expect(commits(response.effects).isEmpty && composer.engineState.isComposing && composer.draft.isEmpty,
                "\(what): nothing put in (\(commits(response.effects)), \(composer.draft))")
    }

    @Test func rightAtTheEndBrowsesTheCandidates() {
        let (composer, engine) = pinyin(horizontal: true)
        #expect(composer.engineState.cursor == composer.engineState.preedit.count, "the caret starts at the end")
        pressTaken(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 1, "→ at the end: the next candidate (\(composer.engineState.highlighted))")
        #expect(caretKeys(engine).isEmpty, "→ at the end: the caret stays (\(engine.keys.map(\.keycode)))")
        pressTaken(composer, Self.left, "← while browsing")
        #expect(engine.keys.last?.keycode == RimeKey.up && engine.keys.last?.mask == 0,
                "← while browsing: the previous candidate, as before (\(engine.keys.map(\.keycode)))")
        #expect(caretKeys(engine).isEmpty, "← while browsing: the caret stays")
    }

    @Test func upAndDownStillTurnThePageInARow() {
        let (composer, engine) = pinyin(horizontal: true)
        pressTaken(composer, downKey, "↓")
        pressTaken(composer, upKey, "↑")
        #expect(engine.keys.map(\.keycode) == [RimeKey.pageDown, RimeKey.pageUp], "\(engine.keys.map(\.keycode))")
    }

    @Test func noKeyOfThePinyinLineReachesTheApp() {
        let (composer, _) = pinyin(horizontal: true)
        let keys: [(KeyEvent, String)] = [
            (Self.left, "←"), (Self.left, "← again"), (Self.right, "→"), (Self.right, "→ again"), (Self.right, "→ at the end"),
            (Self.left, "← while browsing"), (Self.optionLeft, "⌥←"), (Self.optionRight, "⌥→"), (Self.commandLeft, "⌘←"),
            (Self.commandRight, "⌘→"), (Self.home, "Home"), (Self.end, "End"), (downKey, "↓"), (upKey, "↑"),
        ]
        for (key, name) in keys { pressTaken(composer, key, name) }
        #expect(composer.engine?.rawInput == "nihao", "the pinyin as typed (\(composer.engine?.rawInput ?? "-"))")
    }

    @Test func escClears() {
        for browse in [false, true] {
            let (composer, _) = pinyin(horizontal: true)
            if browse { pressTaken(composer, Self.right, "→") }
            let response = composer.handleKeyDown(escKey)
            #expect(response.handled && commits(response.effects).isEmpty, "Esc (browsing: \(browse)): nothing put in")
            #expect(!composer.engineState.isComposing && composer.draft.isEmpty && composer.engine?.rawInput == "",
                    "Esc (browsing: \(browse)): cleared")
        }
    }

    @Test func aColumnKeepsItsKeys() {
        let (composer, engine) = pinyin(horizontal: false)
        for (key, name) in [(Self.right, "→"), (Self.left, "←"), (Self.left, "← on the first page"), (downKey, "↓"), (upKey, "↑")] {
            pressTaken(composer, key, "in a column: \(name)")
        }
        #expect(engine.keys.map(\.keycode) == [RimeKey.pageDown, RimeKey.pageUp, RimeKey.pageUp, RimeKey.down, RimeKey.up],
                "in a column: ← → turn the page, ↑↓ move (\(engine.keys.map(\.keycode)))")
        #expect(caretKeys(engine).isEmpty)
    }

    @Test(arguments: [true, false])
    func hindiIsUnchanged(horizontal: Bool) {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.hindiTables = PackData.hindi
        composer.inputLanguages = [.english, .hindi]
        composer.setInputMode(.hindi)
        composer.horizontalCandidates = horizontal
        for character in "kamra" { _ = composer.handleKeyDown(k(String(character))) }
        let spellings = composer.engineState.candidates.map(\.text)
        let layout = horizontal ? "in a row" : "in a column"
        if horizontal {
            pressTaken(composer, Self.right, "Hindi →")
            #expect(composer.engineState.highlighted == 1, "Hindi \(layout): → the next spelling")
            pressTaken(composer, Self.left, "Hindi ←")
            #expect(composer.engineState.highlighted == 0, "Hindi \(layout): ← the previous spelling")
        } else {
            pressTaken(composer, downKey, "Hindi ↓")
            #expect(composer.engineState.highlighted == 1, "Hindi \(layout): ↓ the next spelling")
            pressTaken(composer, Self.right, "Hindi →")
            #expect(composer.engineState.highlighted == 1, "Hindi \(layout): → turns none")
        }
        let before = composer.engineState
        pressTaken(composer, Self.left, "Hindi ← \(layout)")
        #expect(composer.engineState == before, "Hindi \(layout): ← does nothing more (\(composer.engineState))")
        #expect(composer.engineState.candidates.map(\.text) == spellings, "Hindi \(layout): the same spellings")
    }

    @Test(arguments: [true, false])
    func afterTheMagicKeyTheArrowsAreThoseOfNormalTyping(horizontal: Bool) throws {
        let engine = FakeEngine()
        let composer = Composer(engine: engine, voiceEnabled: false, actionKey: .enter)
        composer.commands = Command.builtins
        composer.horizontalCandidates = horizontal
        _ = composer.handleKeyDown(Self.at)
        for character in "nihao" { _ = composer.handleKeyDown(k(String(character))) }
        try #require(composer.oneAt != nil && composer.engineState.isComposing && composer.engineState.candidates.count > 1)
        engine.keys = []
        for key in [Self.right, Self.left, Self.left] { #expect(composer.handleKeyDown(key).handled) }
        let wanted = horizontal ? [RimeKey.down, RimeKey.up, RimeKey.up] : [RimeKey.pageDown, RimeKey.pageUp, RimeKey.pageUp]
        #expect(engine.keys.map(\.keycode) == wanted, "after the magic key: ← → as in normal typing (\(engine.keys.map(\.keycode)))")
        #expect(caretKeys(engine).isEmpty && composer.oneAt != nil && composer.engineState.isComposing)
    }

    @Test(arguments: [true, false])
    func aFollowUpsPinyinIsUnchanged(horizontal: Bool) throws {
        let engine = FakeEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.horizontalCandidates = horizontal
        composer.setInputMode(.english)
        _ = composer.handleKeyDown(Self.at)
        _ = composer.handleKeyDown(k("i"))
        _ = composer.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        for character in "hello" { _ = composer.handleKeyDown(k(String(character))) }
        _ = composer.handleKeyDown(enterKey)
        _ = composer.receive(ConversionResult(versions: [CandidateLine("Hi."), CandidateLine("Howdy.")]), isFinal: true, id: 1)
        try #require(composer.canRefine)
        _ = composer.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
        _ = composer.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        for character in "nihao" { _ = composer.handleKeyDown(k(String(character))) }
        try #require(composer.refineIsComposing)
        engine.keys = []
        for key in [Self.right, Self.left, Self.left] { _ = composer.handleKeyDown(key) }
        #expect(engine.keys.map(\.keycode) == [RimeKey.down, RimeKey.up, RimeKey.up],
                "a follow-up's pills: ← → move along them, as before (\(engine.keys.map(\.keycode)))")
        #expect(caretKeys(engine).isEmpty && composer.refineLine == "nihao")
    }
}
