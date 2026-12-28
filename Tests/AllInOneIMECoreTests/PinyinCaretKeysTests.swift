import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class CaretEngine: PinyinEngine {
    var raw: String
    let ends: [Int]
    var caret: Int
    var highlighted = 0
    var page = 0
    var keys: [(keycode: Int32, mask: Int32)] = []

    init(_ raw: String = "dwzdwda", ends: [Int] = [1, 2, 3, 4, 5, 7]) {
        (self.raw, self.ends, caret) = (raw, ends, raw.count)
    }

    var stops: [Int] { [0] + ends.filter { $0 < raw.count } + [raw.count] }

    var preedit: String {
        let letters = Array(raw)
        var parts: [String] = []
        var from = 0
        for end in ends where end <= caret && end > from {
            parts.append(String(letters[from..<end]))
            from = end
        }
        if caret > from { parts.append(String(letters[from..<caret])) }
        let before = parts.joined(separator: " ")
        guard caret < letters.count else { return before }
        return caret == 0 ? stopsSpelledOut : before + String(letters[caret...])
    }

    private var stopsSpelledOut: String {
        let letters = Array(raw)
        return zip(stops, stops.dropFirst()).map { String(letters[$0..<$1]) }.joined(separator: " ")
    }

    var cursor: Int {
        guard caret > 0 else { return 0 }
        return caret == raw.count ? preedit.count : preedit.count - (raw.count - caret)
    }

    private func move(to position: Int) {
        caret = position
        (highlighted, page) = (0, 0)
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        keys.append((keycode, mask))
        guard !raw.isEmpty || (0x61...0x7A).contains(keycode) else { return false }
        let alt = mask & RimeKey.altMask != 0
        switch keycode {
        case RimeKey.left where alt:
            if caret == 0 { move(to: raw.count) }
            move(to: stops.last { $0 < caret } ?? 0)
        case RimeKey.right where alt:
            move(to: caret == raw.count ? stops[1] : stops.first { $0 > caret } ?? raw.count)
        case RimeKey.left where mask == 0: move(to: max(caret - 1, 0))
        case RimeKey.right where mask == 0: move(to: min(caret + 1, raw.count))
        case RimeKey.home where mask == 0: move(to: 0)
        case RimeKey.end where mask == 0: move(to: raw.count)
        case RimeKey.down where mask == 0: highlighted = min(highlighted + 1, 2)
        case RimeKey.up where mask == 0: highlighted = max(highlighted - 1, 0)
        case RimeKey.pageDown where mask == 0: (page, highlighted) = (page + 1, 0)
        case RimeKey.pageUp where mask == 0: (page, highlighted) = (max(page - 1, 0), 0)
        case RimeKey.escape: raw = ""
        case 0x61...0x7A where mask == 0:
            raw.insert(Character(Unicode.Scalar(UInt8(keycode))), at: raw.index(raw.startIndex, offsetBy: caret))
            move(to: caret + 1)
        default: break
        }
        return true
    }

    func takeCommit() -> String? { nil }

    func snapshot() -> EngineSnapshot {
        guard !raw.isEmpty else { return EngineSnapshot() }
        let before = String(raw.prefix(caret == 0 ? raw.count : caret))
        let candidates = (1...3).map { EngineCandidate(label: String($0), text: "\(before)#\(page)-\($0)") }
        return EngineSnapshot(isComposing: true, preedit: preedit, cursor: cursor, candidates: candidates,
                              highlighted: highlighted, pageNumber: page, isLastPage: false)
    }

    var picked = 0

    func placeCaret(atLetter letter: Int) -> Bool { PinyinCaret.place(self, atLetter: letter, start: picked) }

    func selectCandidate(onPage index: Int) -> Bool { false }
    func commitComposition() -> String? { nil }
    var rawInput: String { raw }
    func clearComposition() { raw = "" }
    func setAsciiMode(_ on: Bool) {}
}

final class HintEngine: PinyinEngine {
    let raw = "zwo"
    var caret = 3
    var highlighted = 0

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        switch keycode {
        case RimeKey.left where mask == 0: (caret, highlighted) = (max(caret - 1, 0), 0)
        case RimeKey.right where mask == 0: (caret, highlighted) = (min(caret + 1, raw.count), 0)
        case RimeKey.down: highlighted = min(highlighted + 1, 2)
        case RimeKey.up: highlighted = max(highlighted - 1, 0)
        default: break
        }
        return true
    }

    func takeCommit() -> String? { nil }

    func snapshot() -> EngineSnapshot {
        let preedit = String(raw.prefix(caret)) + "〔拼音〕" + String(raw.dropFirst(caret))
        let candidates = ["我", "握", "窝"].enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) }
        return EngineSnapshot(isComposing: true, preedit: preedit, cursor: caret, candidates: candidates, highlighted: highlighted)
    }

    func selectCandidate(onPage index: Int) -> Bool { false }
    func commitComposition() -> String? { nil }
    var rawInput: String { raw }
    func clearComposition() {}
    func setAsciiMode(_ on: Bool) {}
    func placeCaret(atLetter letter: Int) -> Bool { PinyinCaret.place(self, atLetter: letter) }
}

@Suite(MacTerms())
struct PinyinCaretKeysTests {
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let right = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")
    static let commandLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .command)
    static let commandRight = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .command)

    func typing(horizontal: Bool = true) -> (Composer, CaretEngine) {
        let engine = CaretEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.horizontalCandidates = horizontal
        composer.refreshEngineState()
        engine.keys = []
        return (composer, engine)
    }

    func line(_ composer: Composer) -> String {
        let state = composer.engineState
        return String(state.preedit.prefix(state.cursor)) + "|" + String(state.preedit.dropFirst(state.cursor))
    }

    func press(_ composer: Composer, _ key: KeyEvent, _ what: String) {
        let response = composer.handleKeyDown(key)
        #expect(response.handled && commits(response.effects).isEmpty && composer.engineState.isComposing, "\(what): taken, nothing put in")
    }

    @Test func leftMovesTheCaretASyllableBack() {
        let (composer, engine) = typing()
        #expect(line(composer) == "d w z d w da|")
        press(composer, Self.left, "←")
        #expect(line(composer) == "d w z d w|da", "← a syllable back: \(line(composer))")
        #expect(!engine.keys.isEmpty && engine.keys.allSatisfy { $0.keycode == RimeKey.left && $0.mask == 0 },
                "← is librime's ← to the syllable's start (\(engine.keys))")
        press(composer, Self.left, "← again")
        #expect(line(composer) == "d w z d|wda" && composer.engineState.highlighted == 0)
    }

    @Test func rightInsideThePinyinMovesTheCaretOnThenBrowsesAtTheEnd() {
        let (composer, engine) = typing()
        press(composer, Self.left, "←")
        press(composer, Self.left, "←")
        engine.keys = []
        press(composer, Self.right, "→ inside")
        #expect(line(composer) == "d w z d w|da", "→ a letter on: \(line(composer))")
        #expect(engine.keys.map(\.keycode) == [RimeKey.right] && engine.keys.map(\.mask) == [0], "librime's → (\(engine.keys))")
        press(composer, Self.right, "→ inside, into da")
        #expect(line(composer) == "d w z d w d|a" && composer.engineState.highlighted == 0)
        press(composer, Self.right, "→ inside")
        #expect(line(composer) == "d w z d w da|" && composer.engineState.highlighted == 0)
        press(composer, Self.right, "→ at the end")
        #expect(line(composer) == "d w z d w da|" && composer.engineState.highlighted == 1, "→ at the end: candidate 2")
    }

    @Test func leftWhileBrowsingGoesBackACandidateThenMovesTheCaret() {
        let (composer, _) = typing()
        press(composer, Self.right, "→ at the end")
        press(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 2)
        press(composer, Self.left, "← while browsing")
        press(composer, Self.left, "← while browsing")
        #expect(composer.engineState.highlighted == 0 && line(composer) == "d w z d w da|", "back on candidate 1, the caret at the end")
        press(composer, Self.left, "← on candidate 1")
        #expect(line(composer) == "d w z d w|da")
        press(composer, downKey, "↓")
        #expect(composer.engineState.pageNumber == 1)
        press(composer, Self.left, "← on another page")
        #expect(line(composer) == "d w z d w|da", "the caret stays while browsing")
    }

    @Test func leftAtTheStartDoesNothing() {
        let (composer, engine) = typing()
        for _ in 0..<6 { press(composer, Self.left, "←") }
        #expect(line(composer) == "|d w z d w da")
        engine.keys = []
        press(composer, Self.left, "← at the start")
        #expect(line(composer) == "|d w z d w da" && engine.keys.isEmpty, "← at the start: nothing (\(line(composer)), \(engine.keys))")
        press(composer, Self.right, "→ from the start")
        #expect(line(composer) == "d|wzdwda")
    }

    @Test func commandArrowsGoToTheStartAndTheEnd() {
        let (composer, engine) = typing()
        press(composer, Self.commandLeft, "⌘←")
        #expect(line(composer) == "|d w z d w da" && engine.keys.last?.keycode == RimeKey.home)
        press(composer, Self.commandRight, "⌘→")
        #expect(line(composer) == "d w z d w da|" && engine.keys.last?.keycode == RimeKey.end)
    }

    @Test func aClickPlacesTheCaret() {
        for (index, expected) in [(5, "d w z|dwda"), (6, "d w z|dwda"), (1, "d|wzdwda"), (0, "|d w z d w da"), (11, "d w z d w d|a"),
                                  (12, "d w z d w da|"), (99, "d w z d w da|"), (-3, "|d w z d w da")] {
            let (composer, engine) = typing()
            let effects = composer.placeCaret(atIndex: index)
            #expect(line(composer) == expected, "a click at \(index): \(line(composer))")
            #expect(engine.keys.allSatisfy { $0.mask == 0 && [RimeKey.left, RimeKey.right].contains($0.keycode) }, "\(engine.keys)")
            #expect(commits(effects).isEmpty && composer.engineState.highlighted == 0)
            #expect(effects.contains(.updateMarkedText) == (expected != "d w z d w da|"), "\(index): \(effects)")
        }
        let (composer, _) = typing()
        _ = composer.placeCaret(atIndex: 3)
        #expect(line(composer) == "d w|zdwda")
        _ = composer.placeCaret(atIndex: 9)
        #expect(line(composer) == "d w z d w|da", "the line as it is now (\(line(composer)))")
    }

    @Test func aClickStopsWhereWhatIsPickedEnds() {
        let (composer, engine) = typing()
        engine.picked = 3
        _ = composer.placeCaret(atIndex: 1)
        #expect(engine.caret == 3, "\(line(composer))")
    }

    @Test func aClickWhileBrowsingHighlightsTheFirst() {
        let (composer, _) = typing()
        press(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 1)
        let effects = composer.placeCaret(atIndex: 12)
        #expect(composer.engineState.highlighted == 0 && line(composer) == "d w z d w da|" && effects.contains(.updateMarkedText))
    }

    @Test(arguments: [1, 3])
    func aClickWithAWordFirstHighlightsTheFirstRow(rights: Int) {
        let base = CaretEngine("bedrock", ends: [3, 5, 6, 7])
        let engine = EnglishWordsEngine(base: base, dictionary: EnglishDictionary([]), words: ["Bedrock"])
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.horizontalCandidates = true
        composer.refreshEngineState()
        #expect(composer.engineState.candidates.first?.text == "Bedrock" && composer.engineState.highlighted == 0, "\(composer.engineState)")
        for _ in 0..<rights { press(composer, Self.right, "→ at the end") }
        #expect(composer.engineState.highlighted == rights && base.highlighted == rights - 1 && composer.hidesPinyinCaret)
        let effects = composer.placeCaret(atIndex: composer.engineState.preedit.count)
        #expect(composer.engineState.highlighted == 0 && composer.engineState.candidates.first?.text == "Bedrock", "\(composer.engineState)")
        #expect(!composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == 7 && effects.contains(.updateMarkedText))
        #expect(base.caret == 7 && commits(effects).isEmpty)
    }

    @Test(arguments: [true, false])
    func theCaretIsHiddenWhileBrowsing(horizontal: Bool) {
        let (composer, _) = typing(horizontal: horizontal)
        #expect(!composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == 12)
        press(composer, horizontal ? Self.right : downKey, "the next candidate")
        #expect(composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == nil, "browsing: no caret")
        #expect(SessionText.panelInput(composer)?.text == "d w z d w da")
        press(composer, horizontal ? Self.left : upKey, "back on the first")
        #expect(!composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == 12)
        press(composer, horizontal ? downKey : Self.right, "the next page")
        #expect(composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == nil, "another page: no caret")
    }

    @Test func aClickWhereThereIsNoCaretToPlace() {
        let hindi = Composer(engine: FakeEngine(), actionKey: .enter)
        hindi.hindiTables = PackData.hindi
        hindi.inputLanguages = [.english, .hindi]
        hindi.setInputMode(.hindi)
        hindi.horizontalCandidates = true
        for character in "kamra" { _ = hindi.handleKeyDown(k(String(character))) }
        _ = hindi.handleKeyDown(Self.right)
        #expect(hindi.engineState.highlighted == 1 && hindi.placeCaret(atIndex: 0).isEmpty && !hindi.hidesPinyinCaret)
        #expect(SessionText.panelInput(hindi)?.caret != nil)
        let engine = CaretEngine("")
        let oneAt = Composer(engine: engine, voiceEnabled: false, actionKey: .enter)
        oneAt.commands = Command.builtins
        _ = oneAt.handleKeyDown(KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift))
        for character in "ni" { _ = oneAt.handleKeyDown(k(String(character))) }
        #expect(oneAt.oneAt != nil && oneAt.engineState.isComposing)
        #expect(!oneAt.placeCaret(atIndex: 1).isEmpty && engine.caret == 0, "one @'s pinyin takes the caret: \(engine.caret)")
        let fake = Composer(engine: FakeEngine(), actionKey: .enter)
        for character in "nihao" { _ = fake.handleKeyDown(k(String(character))) }
        #expect(fake.placeCaret(atIndex: 0).isEmpty && fake.engineState.cursor == 5)
    }

    @Test func aClickThroughASession() {
        let engine = CaretEngine("")
        var config = Config.default
        config.uiLanguage = "en"
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        let host = FakeHost(services: services)
        host.focus()
        host.type("dwzdwda")
        #expect(host.panel?.input?.caret == 12 && host.panel?.input?.text == "d w z d w da", "\(String(describing: host.panel?.input))")
        host.send(.placeCaret(5))
        #expect(host.panel?.input?.caret == 5 && host.panel?.input?.text == "d w z d w da", "\(String(describing: host.panel?.input))")
        #expect(host.panel?.rows.first?.text == "dwz#0-1" && host.document.isEmpty)
    }

    @Test func aClickOnTheLineFindsTheNearestBoundary() {
        let end = PanelModel.Input(text: "d w z d w da", caret: 12)
        #expect(end.line == "d w z d w da▏")
        #expect([-5, 0, 1, 6, 11, 12, 13, 99].map(end.boundary(atDrawn:)) == [0, 0, 1, 6, 11, 12, 12, 12])
        let moved = PanelModel.Input(text: "d w zdwda", caret: 5)
        #expect(moved.line == "d w z▏dwda")
        #expect([4, 5, 6, 7, 10, 11].map(moved.boundary(atDrawn:)) == [4, 5, 5, 6, 9, 9])
        let prompt = PanelModel.Input(prompt: "› ", text: "nihao", caret: nil)
        #expect([0, 1, 2, 3, 7, 99].map(prompt.boundary(atDrawn:)) == [0, 0, 0, 1, 5, 5])
    }

    @Test(arguments: ["\u{301}", "\u{FE0F}", "\u{200D}"])
    func aTextStartingWithACombiningMark(first: String) {
        for caret in [nil, 0, 1, 2, 4] {
            let input = PanelModel.Input(prompt: "refine › ", text: first + "abc", caret: caret)
            let found = (-2...(input.line.utf16.count + 3)).map(input.boundary(atDrawn:))
            #expect(found.allSatisfy { (0...4).contains($0) } && found == found.sorted() && found.last == 4, "\(String(describing: caret)): \(found)")
            let start = "refine › ".utf16.count
            #expect(input.boundary(atDrawn: start) == 0 && input.boundary(atDrawn: start + 1 + (caret == 0 ? 1 : 0)) == 1, "\(String(describing: caret)): \(found)")
        }
        #expect(PanelModel.Input(prompt: "refine › ", text: first + "abc", caret: 2).line == "refine › " + first + "a▏bc")
    }

    @Test func lettersLeaveTheDelimitersOut() {
        #expect(PinyinCaret.letters(before: 5, in: "d w z d w da") == 3)
        #expect(PinyinCaret.letters(before: 6, in: "xi'an") == 4 && PinyinCaret.letters(before: -1, in: "abc") == 0)
        #expect(PinyinCaret.letters(before: 5, in: "但我知道w da") == 5)
    }

    @Test func wubiMovesItsCaretALetterAtATime() {
        let (composer, engine) = typing()
        composer.pinyinScheme = .wubi
        press(composer, Self.left, "← in Wubi")
        #expect(engine.caret == 6 && !engine.keys.isEmpty && engine.keys.allSatisfy { $0.mask == 0 }, "← a letter back: \(engine.keys)")
        press(composer, Self.left, "← again")
        #expect(engine.caret == 5 && composer.engineState.highlighted == 0 && !composer.hidesPinyinCaret)
        press(composer, Self.right, "→ inside")
        press(composer, Self.right, "→ inside")
        #expect(engine.caret == 7 && composer.engineState.highlighted == 0, "→ a letter on, back to the end")
        press(composer, Self.right, "→ at the end")
        #expect(engine.caret == 7 && composer.engineState.highlighted == 1 && composer.hidesPinyinCaret, "→ at the end: candidate 2")
        #expect(!composer.placeCaret(atIndex: 0).isEmpty, "a click places it")

        let (picked, pickedEngine) = typing()
        picked.pinyinScheme = .wubi
        pickedEngine.picked = 6
        press(picked, Self.left, "← to where the pick ends")
        let atThePick = picked.engineState
        press(picked, Self.left, "← where the pick ends")
        #expect(pickedEngine.caret == 6 && picked.engineState == atThePick, "never into what is picked (\(pickedEngine.caret))")
    }

    @Test func wubiLookupsHintIsNotWhereTheCaretGoes() {
        let engine = HintEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.pinyinScheme = .wubi
        composer.horizontalCandidates = true
        composer.refreshEngineState()
        press(composer, Self.right, "→ at the end of the lookup")
        #expect(composer.engineState.highlighted == 1 && engine.caret == 3, "→ at the end: candidate 2 (\(composer.engineState))")
        press(composer, Self.left, "← while browsing")
        #expect(composer.engineState.highlighted == 0 && engine.caret == 3)
        press(composer, Self.left, "← on candidate 1")
        #expect(engine.caret == 2 && composer.engineState.preedit == "zw〔拼音〕o", "← a letter back: \(composer.engineState.preedit)")
    }

    @Test func aColumnTurnsThePageWithLeftAndRight() {
        let (composer, engine) = typing(horizontal: false)
        press(composer, Self.right, "→ in a column")
        press(composer, Self.left, "← in a column")
        #expect(engine.keys.map(\.keycode) == [RimeKey.pageDown, RimeKey.pageUp] && line(composer) == "d w z d w da|")
    }
}
