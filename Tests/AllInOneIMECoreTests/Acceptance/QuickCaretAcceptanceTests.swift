import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private final class QuickCaretEngine: PinyinEngine {
    static let pageSize = 5
    static let table: [String: [String]] = [
        "o": ["人"],
        "of": ["你", "無", "係", "焦", "偽", "鶴", "繁"],
        "ofh": ["人少", "仯", "你", "無", "係"],
        "ofhi": ["你的", "你得", "你我", "無私", "無風", "你等", "無我"],
        "h": ["竹", "丿"],
        "hi": ["的", "我", "等", "得", "風", "特"],
        "x": ["的"],
        "z": ["我"],
    ]

    private(set) var raw = ""
    private(set) var caret = 0
    private var picked = "", pickedLetters = ""
    private(set) var highlighted = 0
    private(set) var page = 0
    private var ascii = false
    private var pendingCommit: String?
    var keys: [(keycode: Int32, mask: Int32)] = []
    private(set) var selected: [String] = []

    private var active: String { caret == 0 || caret == raw.count ? raw : String(raw.prefix(caret)) }
    private var all: [String] { raw.isEmpty ? [] : Self.table[active] ?? [active] }
    private var lastPage: Int { max((all.count - 1) / Self.pageSize, 0) }
    private var onPage: [String] { Array(all.dropFirst(page * Self.pageSize).prefix(Self.pageSize)) }

    private func move(to position: Int) {
        caret = min(max(position, 0), raw.count)
        (highlighted, page) = (0, 0)
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        keys.append((keycode, mask))
        if ascii { return false }
        if (0x61...0x7A).contains(keycode), mask == 0 {
            raw.insert(Character(Unicode.Scalar(UInt8(keycode))), at: raw.index(raw.startIndex, offsetBy: caret))
            move(to: caret + 1)
            return true
        }
        guard !raw.isEmpty else { return false }
        let jumps = mask & (RimeKey.altMask | RimeKey.controlMask) != 0
        switch keycode {
        case RimeKey.left: move(to: jumps ? 0 : caret - 1)
        case RimeKey.right: move(to: jumps ? raw.count : caret + 1)
        case RimeKey.home: move(to: 0)
        case RimeKey.end: move(to: raw.count)
        case RimeKey.down:
            if highlighted + 1 < onPage.count { highlighted += 1 } else if page < lastPage { (page, highlighted) = (page + 1, 0) }
        case RimeKey.up:
            if highlighted > 0 { highlighted -= 1 } else if page > 0 { page -= 1; highlighted = onPage.count - 1 }
        case RimeKey.pageDown: if page < lastPage { (page, highlighted) = (page + 1, 0) }
        case RimeKey.pageUp: if page > 0 { (page, highlighted) = (page - 1, 0) }
        case RimeKey.space: return pick(highlighted)
        case 0x31...0x35: return pick(Int(keycode - 0x31))
        case RimeKey.returnKey:
            emit(picked + raw)
            clear()
        case RimeKey.backSpace:
            guard caret > 0 else { return true }
            raw.remove(at: raw.index(raw.startIndex, offsetBy: caret - 1))
            move(to: caret - 1)
            if raw.isEmpty { clear() }
        case RimeKey.escape: clear()
        default: break
        }
        return true
    }

    private func pick(_ index: Int) -> Bool {
        guard onPage.indices.contains(index) else { return true }
        let letters = active.count
        picked += onPage[index]
        pickedLetters += raw.prefix(letters)
        raw.removeFirst(letters)
        move(to: raw.count)
        if raw.isEmpty {
            emit(picked)
            clear()
        }
        return true
    }

    private func clear() {
        (raw, caret, picked, pickedLetters, highlighted, page) = ("", 0, "", "", 0, 0)
    }

    private func emit(_ text: String) { pendingCommit = (pendingCommit ?? "") + text }

    func takeCommit() -> String? {
        defer { pendingCommit = nil }
        return pendingCommit
    }

    func snapshot() -> EngineSnapshot {
        guard !raw.isEmpty else { return EngineSnapshot(isAsciiMode: ascii) }
        let candidates = onPage.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) }
        return EngineSnapshot(isComposing: true, preedit: picked + raw, cursor: picked.count + caret, candidates: candidates,
                              highlighted: highlighted, pageNumber: page, isLastPage: page == lastPage, isAsciiMode: ascii)
    }

    func selectCandidate(onPage index: Int) -> Bool { !raw.isEmpty && onPage.indices.contains(index) && pick(index) }

    func commitComposition() -> String? {
        guard !raw.isEmpty else { return nil }
        _ = pick(highlighted)
        if !raw.isEmpty {
            emit(picked + raw)
            clear()
        }
        return takeCommit()
    }

    var rawInput: String { pickedLetters + raw }
    func clearComposition() { clear() }
    func setAsciiMode(_ on: Bool) { ascii = on }

    func selectSchema(_ id: String) -> Bool {
        selected.append(id)
        return true
    }

    func placeCaret(atLetter letter: Int) -> Bool { PinyinCaret.place(self, atLetter: letter, start: picked.count) }
}

@Suite(MacTerms())
struct QuickCaretAcceptanceTests {
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let right = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")
    static let commandLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .command)
    static let commandRight = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .command)
    static let home = KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}")
    static let end = KeyEvent(keyCode: VirtualKey.end, characters: "\u{F72B}")
    static let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    static let table = QuickCaretEngine.table.mapValues { Array($0.prefix(QuickCaretEngine.pageSize)) }

    private func quick(_ code: String = "ofhi", horizontal: Bool = true) -> (Composer, QuickCaretEngine) {
        let engine = QuickCaretEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.pinyinScheme = .quick
        composer.horizontalCandidates = horizontal
        for character in code { _ = composer.handleKeyDown(k(String(character))) }
        engine.keys = []
        return (composer, engine)
    }

    private func line(_ composer: Composer) -> String {
        let state = composer.engineState
        return String(state.preedit.prefix(state.cursor)) + "|" + String(state.preedit.dropFirst(state.cursor))
    }

    private func words(_ composer: Composer) -> [String] { composer.engineState.candidates.map(\.text) }

    private func pressTaken(_ composer: Composer, _ key: KeyEvent, _ what: String,
                            sourceLocation: SourceLocation = #_sourceLocation) {
        let response = composer.handleKeyDown(key)
        #expect(response.handled, "\(what): taken, not the app's", sourceLocation: sourceLocation)
        #expect(commits(response.effects).isEmpty && composer.engineState.isComposing && composer.draft.isEmpty,
                "\(what): nothing put in (\(commits(response.effects)), \(line(composer)))", sourceLocation: sourceLocation)
    }

    @Test func thePanelShowsTheLettersTyped() {
        let (composer, _) = quick()
        let input = SessionText.panelInput(composer)
        #expect(input?.text == "ofhi" && input?.caret == 4, "\(String(describing: input))")
        #expect(input?.text.allSatisfy { $0.isASCII && $0.isLetter } == true, "Latin letters only: \(String(describing: input))")
    }

    @Test func leftMovesTheCaretOneLetterBack() {
        let (composer, engine) = quick()
        #expect(line(composer) == "ofhi|" && words(composer) == Self.table["ofhi"], "the caret starts at the end")
        pressTaken(composer, Self.left, "←")
        #expect(line(composer) == "ofh|i", "← one letter back: \(line(composer))")
        #expect(words(composer) == Self.table["ofh"] && composer.engineState.highlighted == 0, "the candidates of ofh: \(words(composer))")
        pressTaken(composer, Self.left, "← again")
        #expect(line(composer) == "of|hi" && words(composer) == Self.table["of"], "← again: \(line(composer)) \(words(composer))")
        #expect(!composer.hidesPinyinCaret, "the caret is drawn")
        #expect(engine.rawInput == "ofhi", "the code as typed (\(engine.rawInput))")
    }

    @Test func leftAtTheStartDoesNothing() {
        let (composer, engine) = quick()
        for expected in ["ofh|i", "of|hi", "o|fhi", "|ofhi"] {
            pressTaken(composer, Self.left, "← toward the start")
            #expect(line(composer) == expected, "← one letter back: \(line(composer)), not \(expected)")
        }
        let atStart = composer.engineState
        for _ in 0..<3 {
            pressTaken(composer, Self.left, "← at the start")
            #expect(composer.engineState == atStart, "← at the start: nothing happens (\(line(composer)))")
        }
        pressTaken(composer, Self.right, "→ at the start")
        #expect(line(composer) == "o|fhi" && words(composer) == Self.table["o"], "→ from the start: \(line(composer))")
        #expect(engine.rawInput == "ofhi")
    }

    @Test func rightInsideTheCodeMovesOneLetterOn() {
        let (composer, _) = quick()
        for _ in 0..<3 { pressTaken(composer, Self.left, "←") }
        #expect(line(composer) == "o|fhi")
        for (expected, code) in [("of|hi", "of"), ("ofh|i", "ofh"), ("ofhi|", "ofhi")] {
            pressTaken(composer, Self.right, "→ inside the code")
            #expect(line(composer) == expected && words(composer) == Self.table[code] && composer.engineState.highlighted == 0,
                    "→ one letter on: \(line(composer)) \(words(composer)), not \(expected)")
        }
        pressTaken(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 1 && line(composer) == "ofhi|", "→ at the end: candidate 2 (\(composer.engineState))")
        #expect(words(composer) == Self.table["ofhi"])
    }

    @Test func rightAtTheEndBrowsesThenLeftComesBackThenMovesTheCaret() {
        let (composer, _) = quick()
        #expect(!composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == 4, "the caret drawn at the end")
        pressTaken(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 1 && line(composer) == "ofhi|", "→: candidate 2 (\(composer.engineState))")
        #expect(composer.hidesPinyinCaret, "browsing: the caret isn't drawn")
        #expect(SessionText.panelInput(composer)?.caret == nil && SessionText.panelInput(composer)?.text == "ofhi",
                "browsing: the panel's line without a caret (\(String(describing: SessionText.panelInput(composer))))")
        pressTaken(composer, Self.left, "← while browsing")
        #expect(composer.engineState.highlighted == 0 && line(composer) == "ofhi|", "← while browsing: candidate 1 (\(composer.engineState))")
        #expect(!composer.hidesPinyinCaret && SessionText.panelInput(composer)?.caret == 4, "back on candidate 1: the caret drawn")
        pressTaken(composer, Self.left, "← on candidate 1")
        #expect(line(composer) == "ofh|i" && words(composer) == Self.table["ofh"], "← on candidate 1: the caret back (\(line(composer)))")
    }

    @Test func browsingGoesAcrossPages() {
        let (composer, _) = quick("of")
        let size = QuickCaretEngine.pageSize
        for _ in 0..<size { pressTaken(composer, Self.right, "→ at the end") }
        #expect(composer.engineState.pageNumber == 1 && composer.engineState.highlighted == 0 && line(composer) == "of|",
                "→ past the page's last: the next page's first (\(composer.engineState))")
        #expect(composer.hidesPinyinCaret, "another page: the caret isn't drawn")
        pressTaken(composer, Self.left, "← on the next page's first")
        #expect(composer.engineState.pageNumber == 0 && composer.engineState.highlighted == size - 1,
                "← on the next page's first: the previous page's last (\(composer.engineState))")
        for _ in 0..<(size - 1) { pressTaken(composer, Self.left, "← while browsing") }
        #expect(composer.engineState.highlighted == 0 && composer.engineState.pageNumber == 0 && !composer.hidesPinyinCaret)
        pressTaken(composer, Self.left, "← on candidate 1")
        #expect(line(composer) == "o|f" && words(composer) == Self.table["o"], "← on candidate 1: the caret back (\(line(composer)))")
    }

    @Test func leftOnAPageTurnedIsStillBrowsing() {
        let (composer, _) = quick("of")
        pressTaken(composer, downKey, "↓")
        #expect(composer.engineState.pageNumber == 1 && composer.hidesPinyinCaret && line(composer) == "of|")
        pressTaken(composer, Self.left, "← on the next page")
        #expect(composer.engineState.pageNumber == 0 && composer.engineState.highlighted == QuickCaretEngine.pageSize - 1
                && line(composer) == "of|", "← on the next page: the previous page's last (\(composer.engineState))")
    }

    @Test func commandArrowsGoToTheStartAndTheEnd() {
        let (composer, engine) = quick()
        pressTaken(composer, Self.commandLeft, "⌘←")
        #expect(line(composer) == "|ofhi" && composer.engineState.highlighted == 0, "⌘←: the start (\(line(composer)))")
        pressTaken(composer, Self.commandRight, "⌘→")
        #expect(line(composer) == "ofhi|" && words(composer) == Self.table["ofhi"], "⌘→: the end (\(line(composer)))")
        pressTaken(composer, Self.left, "←")
        pressTaken(composer, Self.left, "←")
        pressTaken(composer, Self.commandRight, "⌘→ from inside")
        #expect(line(composer) == "ofhi|" && composer.engineState.highlighted == 0, "⌘→ from inside: the end (\(line(composer)))")
        pressTaken(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 1, "→ at the end: candidate 2")
        pressTaken(composer, Self.commandLeft, "⌘← while browsing")
        #expect(line(composer) == "|ofhi" && composer.engineState.highlighted == 0 && !composer.hidesPinyinCaret,
                "⌘← while browsing: the start, candidate 1 (\(line(composer)) \(composer.engineState.highlighted))")
        pressTaken(composer, Self.end, "End")
        #expect(line(composer) == "ofhi|", "End: the end (\(line(composer)))")
        pressTaken(composer, Self.home, "Home")
        #expect(line(composer) == "|ofhi", "Home: the start (\(line(composer)))")
        #expect(engine.rawInput == "ofhi")
    }

    @Test func aClickPutsTheCaretBetweenLetters() throws {
        let (probe, _) = quick()
        let text = probe.markedText, preedit = probe.engineState.preedit
        try #require(text.hasSuffix(preedit), "the panel's line ends with the code (\(text))")
        let start = text.count - preedit.count
        for (index, expected) in [(2, "of|hi"), (1, "o|fhi"), (3, "ofh|i"), (0, "|ofhi"), (4, "ofhi|"), (99, "ofhi|"), (-2, "|ofhi")] {
            let (composer, engine) = quick()
            if index != 4 { pressTaken(composer, Self.left, "← first, so that the click moves it") }
            let before = line(composer)
            let effects = composer.placeCaret(atIndex: start + index)
            #expect(line(composer) == expected, "a click at \(index): \(line(composer)), not \(expected)")
            #expect(commits(effects).isEmpty && composer.engineState.highlighted == 0 && engine.rawInput == "ofhi")
            #expect(effects.contains(.updateMarkedText) == (before != expected), "a click at \(index): the line redrawn (\(effects))")
            let letters = min(max(index, 0), 4)
            if letters > 0, letters < 4 {
                #expect(words(composer) == Self.table[String("ofhi".prefix(letters))], "a click at \(index): \(words(composer))")
            }
        }
    }

    @Test func aClickWhileBrowsingHighlightsTheFirst() {
        let (composer, _) = quick()
        pressTaken(composer, Self.right, "→ at the end")
        #expect(composer.engineState.highlighted == 1 && composer.hidesPinyinCaret)
        let effects = composer.placeCaret(atIndex: composer.markedText.count - 2)
        #expect(line(composer) == "of|hi" && composer.engineState.highlighted == 0 && !composer.hidesPinyinCaret,
                "a click while browsing: \(line(composer)) ⟨\(composer.engineState.highlighted)⟩")
        #expect(SessionText.panelInput(composer)?.caret == composer.markedText.count - 2 && effects.contains(.updateMarkedText))
    }

    @Test func throughASession() throws {
        let engine = QuickCaretEngine()
        var config = Config.default
        config.uiLanguage = "en"
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        config.pinyinScheme = "quick5"
        config.candidateLayout = .horizontal
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        let host = FakeHost(services: services)
        host.focus()
        host.type("ofhi")
        try #require(engine.selected.last == "quick5" && host.composer.pinyinScheme == .quick, "Quick typed (\(engine.selected))")
        func input() -> String { String(describing: host.panel?.input) }
        #expect(host.panel?.input?.text == "ofhi" && host.panel?.input?.caret == 4, "\(input())")
        #expect(host.press(Self.left), "←: taken")
        #expect(host.panel?.input?.caret == 3 && host.panel?.rows.map(\.text) == Self.table["ofh"], "←: \(input())")
        #expect(host.press(Self.right) && host.press(Self.right), "→ →: taken")
        #expect(host.panel?.highlighted == 1 && host.panel?.input?.caret == nil, "browsing: no caret drawn (\(input()))")
        #expect(host.press(Self.left), "← while browsing: taken")
        #expect(host.panel?.highlighted == 0 && host.panel?.input?.caret == 4, "candidate 1: the caret drawn again (\(input()))")
        host.send(.placeCaret(2))
        #expect(host.panel?.input?.caret == 2 && host.panel?.rows.map(\.text) == Self.table["of"], "a click: \(input())")
        let keys: [(KeyEvent, String)] = [
            (Self.left, "←"), (Self.left, "← at the start"), (Self.right, "→"), (Self.commandRight, "⌘→"), (Self.right, "→ at the end"),
            (Self.left, "← while browsing"), (Self.commandLeft, "⌘←"), (Self.end, "End"), (Self.home, "Home"), (downKey, "↓"), (upKey, "↑"),
        ]
        for (key, name) in keys {
            #expect(host.press(key), "\(name): taken, not the app's")
            #expect(host.document.isEmpty && host.composer.engineState.isComposing && engine.rawInput == "ofhi", "\(name): nothing put in")
        }
    }

    @Test func aColumnKeepsItsKeys() {
        let (composer, engine) = quick("of", horizontal: false)
        pressTaken(composer, Self.right, "→ in a column")
        #expect(composer.engineState.pageNumber == 1 && line(composer) == "of|", "→ in a column: the next page (\(composer.engineState))")
        pressTaken(composer, Self.left, "← in a column")
        #expect(composer.engineState.pageNumber == 0 && line(composer) == "of|", "← in a column: the page before (\(composer.engineState))")
        let first = composer.engineState
        pressTaken(composer, Self.left, "← in a column, on the first page")
        #expect(composer.engineState == first, "← on the first page: nothing, the caret stays at the end (\(line(composer)))")
        pressTaken(composer, downKey, "↓ in a column")
        #expect(composer.engineState.highlighted == 1 && line(composer) == "of|", "↓: candidate 2 (\(composer.engineState))")
        pressTaken(composer, upKey, "↑ in a column")
        #expect(composer.engineState == first, "↑: candidate 1")
        #expect(engine.keys.map(\.keycode) == [RimeKey.pageDown, RimeKey.pageUp, RimeKey.pageUp, RimeKey.down, RimeKey.up],
                "in a column: ← → turn the page, ↑↓ move (\(engine.keys.map(\.keycode)))")
    }

    @Test func spaceAndDigitsPick() {
        let (space, _) = quick()
        #expect(commits(space.handleKeyDown(spaceKey)) == ["你的"] && !space.engineState.isComposing)
        let (digit, _) = quick()
        #expect(commits(digit.handleKeyDown(k("2"))) == ["你得"] && !digit.engineState.isComposing)
        let (moved, _) = quick()
        pressTaken(moved, Self.left, "←")
        pressTaken(moved, Self.left, "←")
        var put = commits(moved.handleKeyDown(spaceKey))
        #expect(put.isEmpty && moved.engineState.isComposing && words(moved) == Self.table["hi"],
                "Space with the caret moved: 你 picked, hi still typed (\(put), \(line(moved)))")
        put += commits(moved.handleKeyDown(spaceKey))
        #expect(put.joined() == "你的" && !moved.engineState.isComposing, "then Space: all of it (\(put))")
    }

    @Test func returnPutsTheCodeInAsTyped() {
        let (composer, _) = quick()
        let response = composer.handleKeyDown(enterKey)
        #expect(response.handled && commits(response).joined() + composer.draft == "ofhi" && !composer.engineState.isComposing,
                "Return: \(commits(response)), \(composer.draft)")
    }

    @Test func backspaceAndEscape() {
        let (composer, engine) = quick()
        let response = composer.handleKeyDown(backspaceKey)
        #expect(response.handled && commits(response).isEmpty && engine.rawInput == "ofh" && words(composer) == Self.table["ofh"])
        for browse in [false, true] {
            let (cleared, clearedEngine) = quick()
            if browse { pressTaken(cleared, Self.right, "→") }
            let esc = cleared.handleKeyDown(escKey)
            #expect(esc.handled && commits(esc).isEmpty && !cleared.engineState.isComposing && clearedEngine.rawInput.isEmpty,
                    "Esc (browsing: \(browse)): cleared, nothing put in")
        }
    }

    @Test(arguments: [("x", "的"), ("z", "我")])
    func oneCandidateWaitsForAPick(_ code: String, _ word: String) {
        let (composer, engine) = quick(code)
        #expect(composer.engineState.isComposing && words(composer) == [word] && engine.rawInput == code && composer.draft.isEmpty)
        #expect(commits(composer.handleKeyDown(spaceKey)) == [word])
    }

    @Test func noShapeCodeTapInQuick() {
        let (composer, engine) = quick()
        composer.shapeCode = .moqi
        _ = composer.handleFlagsChanged(key: .modifier(.option, .right), modifiers: [.option, .rightOption], timestamp: 1)
        _ = composer.handleFlagsChanged(key: .modifier(.option, .right), modifiers: [], timestamp: 1.1)
        #expect(engine.rawInput == "ofhi" && !engine.keys.contains { $0.keycode == 0x60 }, "\(engine.keys.map(\.keycode))")
    }

    @Test(arguments: [true, false])
    func afterTheMagicKeyTheArrowsAreThoseOfNormalTyping(horizontal: Bool) throws {
        let engine = QuickCaretEngine()
        let composer = Composer(engine: engine, voiceEnabled: false, actionKey: .enter)
        composer.pinyinScheme = .quick
        composer.commands = Command.builtins
        composer.horizontalCandidates = horizontal
        _ = composer.handleKeyDown(Self.at)
        for character in "ofhi" { _ = composer.handleKeyDown(k(String(character))) }
        try #require(composer.oneAt != nil && composer.engineState.isComposing && composer.engineState.candidates.count > 1)
        engine.keys = []
        let (plain, typed) = quick(horizontal: horizontal)
        for key in [Self.right, Self.left, Self.left] {
            #expect(composer.handleKeyDown(key).handled)
            _ = plain.handleKeyDown(key)
            #expect(composer.engineState == plain.engineState, "\(line(composer)), in normal typing \(line(plain))")
        }
        #expect(engine.keys.map(\.keycode) == typed.keys.map(\.keycode), "\(engine.keys.map(\.keycode)), \(typed.keys.map(\.keycode))")
        #expect(line(composer) == (horizontal ? "ofh|i" : "ofhi|") && composer.oneAt != nil, "\(line(composer))")
        _ = composer.placeCaret(atIndex: 0)
        #expect(line(composer) == "|ofhi", "a click at the start of the code: \(line(composer))")
    }

    @Test(arguments: [true, false])
    func aFollowUpsCodeIsUnchanged(horizontal: Bool) throws {
        let engine = QuickCaretEngine()
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.pinyinScheme = .quick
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
        for character in "ofhi" { _ = composer.handleKeyDown(k(String(character))) }
        try #require(composer.refineIsComposing)
        engine.keys = []
        for key in [Self.right, Self.left, Self.left] { _ = composer.handleKeyDown(key) }
        #expect(engine.keys.map(\.keycode) == [RimeKey.down, RimeKey.up, RimeKey.up],
                "a follow-up's pills: ← → move along them, as before (\(engine.keys.map(\.keycode)))")
        #expect(engine.caret == 4 && composer.refineLine == "ofhi" && composer.placeCaret(atIndex: 0).isEmpty)
    }

    @Test func hindiIsUnchanged() {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.pinyinScheme = .quick
        composer.hindiTables = PackData.hindi
        composer.inputLanguages = [.english, .hindi]
        composer.setInputMode(.hindi)
        composer.horizontalCandidates = true
        for character in "kamra" { _ = composer.handleKeyDown(k(String(character))) }
        pressTaken(composer, Self.right, "Hindi →")
        #expect(composer.engineState.highlighted == 1, "Hindi: → the next spelling")
        #expect(!composer.hidesPinyinCaret && composer.placeCaret(atIndex: 0).isEmpty, "Hindi: no caret to hide or place")
        pressTaken(composer, Self.left, "Hindi ←")
        #expect(composer.engineState.highlighted == 0, "Hindi: ← the previous spelling")
        let before = composer.engineState
        pressTaken(composer, Self.left, "Hindi ← on the first")
        #expect(composer.engineState == before, "Hindi: ← does nothing more")
    }

    @Test func voiceHasNoCaret() {
        let (composer, _) = quick()
        let effects = composer.startVoice()
        #expect(commits(effects) == ["你的"] || composer.draft.hasPrefix("你的"), "the code put in before the voice (\(effects), \(composer.draft))")
        #expect(composer.voice != .off && !composer.engineState.isComposing)
        #expect(!composer.hidesPinyinCaret && composer.placeCaret(atIndex: 0).isEmpty)
    }
}
