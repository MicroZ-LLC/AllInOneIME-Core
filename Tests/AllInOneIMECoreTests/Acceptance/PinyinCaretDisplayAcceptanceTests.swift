import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PinyinCaretDisplayAcceptanceTests {
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let right = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")
    static let optionLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .option)
    static let optionRight = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .option)
    static let commandLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .command)
    static let commandRight = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}", modifiers: .command)

    static let syllables = ZheshiEngine.syllables
    static let letters = ZheshiEngine.word.count

    static func line(_ syllables: [String], caretAfter letters: Int) -> (text: String, caret: Int) {
        var text = "", caret = 0, seen = 0
        for syllable in syllables {
            if letters > seen && letters < seen + syllable.count {
                for (offset, letter) in syllable.enumerated() {
                    if seen + offset == letters {
                        caret = text.count
                    } else if !text.isEmpty {
                        text += " "
                    }
                    text.append(letter)
                }
            } else {
                if !text.isEmpty { text += " " }
                text += syllable
                if seen + syllable.count == letters { caret = text.count }
            }
            seen += syllable.count
        }
        return (text, letters <= 0 ? 0 : caret)
    }

    static func drawn(_ text: String?, _ caret: Int?) -> String {
        guard let text else { return "nil" }
        guard let caret, caret >= 0, caret <= text.count else { return "\"\(text)\" (no caret)" }
        return "\"\(text.prefix(caret))|\(text.dropFirst(caret))\""
    }

    @Test func theLineAsTheSpecDrawsIt() {
        let cases: [(Int, String, Int)] = [
            (18, "zhe shi xi tong pin yin", 23), (8, "zhe shi xi tong pin yin", 10), (0, "zhe shi xi tong pin yin", 0),
            (9, "zhe shi xi to n g pin yin", 12), (10, "zhe shi xi t on g pin yin", 14), (11, "zhe shi xi t o ng pin yin", 16),
            (12, "zhe shi xi tong pin yin", 15), (7, "zhe shi xi tong pin yin", 9), (1, "zh e shi xi tong pin yin", 1),
        ]
        for (letters, text, caret) in cases {
            let made = Self.line(Self.syllables, caretAfter: letters)
            #expect(made.text == text && made.caret == caret, "after \(letters): \(Self.drawn(made.text, made.caret))")
        }
    }

    struct Typing {
        let host: FakeHost
        let engine: ZheshiEngine

        init(horizontal: Bool = true) throws {
            var config = Config.default
            config.uiLanguage = "en"
            config.candidateLayout = horizontal ? .horizontal : .vertical
            config.inputLanguages = [.chinese, .english]
            config.defaultInput = .chinese
            config.autocomplete = false
            let fixed = config
            let engine = ZheshiEngine()
            var services = SessionServices(loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            let host = FakeHost(services: services)
            host.focus()
            for letter in ZheshiEngine.word { host.press(KeyEvent(keyCode: 0, characters: String(letter))) }
            (self.host, self.engine) = (host, engine)
            try #require(engine.rawInput == ZheshiEngine.word && host.composer.engineState.isComposing, "typed: \(engine.rawInput)")
        }

        var input: PanelModel.Input? { host.panel?.input }
        var shown: String { PinyinCaretDisplayAcceptanceTests.drawn(input?.text, input?.caret) }
        var rows: [String] { host.panel?.rows.map(\.text) ?? [] }

        func press(_ key: KeyEvent, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(host.press(key), "\(what): taken, not the app's", sourceLocation: sourceLocation)
            #expect(host.document.isEmpty && host.composer.engineState.isComposing && engine.rawInput == ZheshiEngine.word,
                    "\(what): nothing put in (\(host.document)), the pinyin as typed (\(engine.rawInput))",
                    sourceLocation: sourceLocation)
        }

        func click(_ index: Int) { host.send(.placeCaret(index)) }

        func expectCaret(after letters: Int, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let expected = PinyinCaretDisplayAcceptanceTests.line(ZheshiEngine.syllables, caretAfter: letters)
            let wanted = PinyinCaretDisplayAcceptanceTests.drawn(expected.text, expected.caret)
            #expect(input?.text == expected.text && input?.caret == expected.caret,
                    "\(what): the line \(shown), the spec's \(wanted)", sourceLocation: sourceLocation)
            #expect(host.composer.markedText == expected.text && host.composer.markedCursor == expected.caret,
                    "\(what): the composer's \(PinyinCaretDisplayAcceptanceTests.drawn(host.composer.markedText, host.composer.markedCursor)), the spec's \(wanted)",
                    sourceLocation: sourceLocation)
            #expect(engine.lettersBeforeCaret == letters && host.panel?.highlighted == 0,
                    "\(what): the engine's caret after \(engine.lettersBeforeCaret) letters (\(letters) wanted), highlight \(String(describing: host.panel?.highlighted))",
                    sourceLocation: sourceLocation)
            #expect(rows.first == ZheshiEngine.words[letters]?.first,
                    "\(what): the candidates \(rows.prefix(4)), librime's for the letters before the caret \(ZheshiEngine.words[letters] ?? [])",
                    sourceLocation: sourceLocation)
        }

        func expectBrowsing(_ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let whole = ZheshiEngine.syllables.joined(separator: " ")
            #expect(input?.text == whole && input?.caret == nil, "\(what): the line \(shown), the whole pinyin and no caret wanted",
                    sourceLocation: sourceLocation)
            #expect(host.composer.markedText == whole, "\(what): the composer's \(host.composer.markedText)", sourceLocation: sourceLocation)
        }
    }

    @Test func theLineIsInSyllablesWithTheCaretAtTheEnd() throws {
        let typing = try Typing()
        typing.expectCaret(after: Self.letters, "typed")
        #expect(typing.rows.first == "这是系统拼音", "\(typing.rows)")
    }

    @Test func leftAtABoundaryGoesASyllableBack() throws {
        let typing = try Typing()
        for letters in [15, 12, 8, 6, 3, 0] {
            typing.press(Self.left, "← to \(letters)")
            typing.expectCaret(after: letters, "← to the boundary after \(letters) letters")
        }
        for _ in 0..<2 {
            typing.press(Self.left, "← at the start")
            typing.expectCaret(after: 0, "← at the start does nothing")
        }
    }

    @Test func rightMovesOneLetterAtATime() throws {
        let typing = try Typing()
        for _ in 0..<3 { typing.press(Self.left, "←") }
        typing.expectCaret(after: 8, "← ← ←")
        for letters in 9...Self.letters {
            typing.press(Self.right, "→ to \(letters)")
            typing.expectCaret(after: letters, "→ to after \(letters) letters")
        }
        typing.press(Self.right, "→ at the end")
        #expect(typing.host.panel?.highlighted == 1, "→ at the end: candidate 2 (\(String(describing: typing.host.panel?.highlighted)))")
        typing.expectBrowsing("→ at the end")
    }

    @Test func theCandidatesFollowTheTextBeforeTheCaret() throws {
        let typing = try Typing()
        for _ in 0..<3 { typing.press(Self.left, "←") }
        typing.press(Self.right, "→ into tong")
        typing.expectCaret(after: 9, "→ into tong")
        #expect(typing.rows.first == "这是系统", "t|o n g: \(typing.rows)")
        #expect(typing.rows == typing.host.composer.engineState.candidates.map(\.text), "the panel shows the engine's: \(typing.rows)")
    }

    @Test func leftInsideASyllableGoesToItsStart() throws {
        let typing = try Typing()
        for _ in 0..<3 { typing.press(Self.left, "←") }
        typing.press(Self.right, "→")
        typing.press(Self.right, "→")
        typing.expectCaret(after: 10, "→ → into tong")
        typing.press(Self.left, "← inside tong")
        typing.expectCaret(after: 8, "← inside tong: its start")
        typing.press(Self.left, "← at its start")
        typing.expectCaret(after: 6, "← at a boundary: a syllable back")

        typing.press(Self.right, "→")
        typing.expectCaret(after: 7, "→ into xi")
        typing.press(Self.left, "← inside xi")
        typing.expectCaret(after: 6, "← inside xi: its start")

        typing.press(Self.commandRight, "⌘→")
        typing.press(Self.left, "←")
        typing.press(Self.left, "←")
        typing.press(Self.right, "→ into pin")
        typing.expectCaret(after: 13, "→ into pin")
        typing.press(Self.left, "← inside pin")
        typing.expectCaret(after: 12, "← inside pin: its start")
    }

    @Test func whileBrowsingTheLineIsTheWholePinyin() throws {
        let typing = try Typing()
        typing.press(Self.right, "→ at the end")
        typing.press(Self.right, "→ again")
        typing.expectBrowsing("→ → at the end")
        typing.press(Self.left, "← while browsing")
        typing.press(Self.left, "← while browsing")
        typing.expectCaret(after: Self.letters, "back on candidate 1")

        for _ in 0..<3 { typing.press(Self.left, "←") }
        typing.press(Self.right, "→ into tong")
        typing.expectCaret(after: 9, "→ into tong")
        typing.press(downKey, "↓ a page")
        typing.expectBrowsing("↓ with the caret inside tong")
        typing.press(upKey, "↑ back")
        typing.expectCaret(after: 9, "↑ back on the first page")
    }

    @Test func commandArrowsGoToTheStartAndTheEnd() throws {
        let typing = try Typing()
        typing.press(Self.commandLeft, "⌘←")
        typing.expectCaret(after: 0, "⌘← from the end")
        typing.press(Self.commandRight, "⌘→")
        typing.expectCaret(after: Self.letters, "⌘→ from the start")
        typing.click(12)
        #expect(typing.engine.lettersBeforeCaret == 9, "a click between t and o: after \(typing.engine.lettersBeforeCaret) letters")
        typing.press(Self.commandLeft, "⌘← from inside tong")
        typing.expectCaret(after: 0, "⌘← from inside tong")
        typing.click(13)
        typing.press(Self.commandRight, "⌘→ from inside tong")
        typing.expectCaret(after: Self.letters, "⌘→ from inside tong")
    }

    @Test func optionArrowsKeepTheirSyllableSteps() throws {
        let typing = try Typing()
        typing.press(Self.optionLeft, "⌥←")
        typing.expectCaret(after: 15, "⌥←")
        typing.press(Self.optionLeft, "⌥← again")
        typing.expectCaret(after: 12, "⌥← again")
        typing.press(Self.optionRight, "⌥→")
        typing.expectCaret(after: 15, "⌥→")
    }

    @Test func aClickPutsTheCaretBetweenTheLettersOfTheLineShown() throws {
        let typing = try Typing()
        typing.click(12)
        typing.expectCaret(after: 9, "a click at 12 of the whole line")
        typing.click(15)
        typing.expectCaret(after: 11, "a click at 15 of \(typing.shown)")
        typing.click(16)
        typing.expectCaret(after: 11, "a click at 16, after the space")
        typing.click(12)
        typing.expectCaret(after: 9, "a click at 12 of \(typing.shown)")
        typing.click(10)
        typing.expectCaret(after: 8, "a click at 10, the space before t")
        typing.click(1)
        typing.expectCaret(after: 1, "a click at 1")
        typing.click(0)
        typing.expectCaret(after: 0, "a click at 0")
        typing.click(99)
        typing.expectCaret(after: Self.letters, "a click past the end")
    }

    @Test func aClickWhileBrowsingPlacesTheCaret() throws {
        let typing = try Typing()
        typing.press(Self.right, "→ at the end")
        typing.expectBrowsing("→ at the end")
        typing.click(19)
        typing.expectCaret(after: 15, "a click at 19 while browsing (pin| yin)")
    }

    @Test func aColumnKeepsLeftAndRightForThePage() throws {
        let typing = try Typing(horizontal: false)
        typing.press(Self.right, "→ in a column")
        #expect(typing.engine.page == 1 && typing.engine.lettersBeforeCaret == Self.letters, "→ in a column: the next page")
        typing.press(Self.left, "← in a column")
        typing.expectCaret(after: Self.letters, "← in a column: back on the first page")
    }
}

final class ZheshiEngine: PinyinEngine {
    static let word = "zheshixitongpinyin"
    static let syllables = ["zhe", "shi", "xi", "tong", "pin", "yin"]
    static let boundaries = [0, 3, 6, 8, 12, 15, 18]
    static let before: [Int: String] = [
        1: "z", 2: "zh", 3: "zhe", 4: "zhe s", 5: "zhe sh", 6: "zhe shi", 7: "z he shi x", 8: "zhe shi xi", 9: "zhe shi xi t",
        10: "zhe shi xi to", 11: "zhe shi xi ton", 12: "zhe shi xi tong", 13: "zhe shi xi tong p", 14: "zhe shi xi tong pi",
        15: "zhe shi xi tong pin", 16: "zhe shi xi tong pin y", 17: "zhe shi xi tong pin yi",
    ]
    static let words: [Int: [String]] = [
        0: ["这是系统拼音", "这是", "这时", "这事"], 1: ["在", "这", "子", "中"], 2: ["这", "中", "🀄", "只"], 3: ["这", "着", "者", "折"],
        4: ["这是", "这时", "这事", "最合适"], 5: ["这是", "这时", "这事", "这时候"], 6: ["这是", "这时", "这事", "这使"],
        7: ["综合实习", "综合实训", "这是想", "这是"], 8: ["这实习", "这是", "这时", "这事"], 9: ["这是系统", "综合实习", "这是", "这时"],
        10: ["这是系统", "这是", "这时", "这事"], 11: ["这是系统", "这是", "这时", "这事"], 12: ["这是系统", "这是", "这时", "这事"],
        13: ["这是系统盘", "综合实习", "这是", "这时"], 14: ["这是系统皮", "这是", "这时", "这事"], 15: ["这是系统品", "这是", "这时", "这事"],
        16: ["这是系统聘用", "综合实习", "这是", "这时"], 17: ["这是系统拼一", "这是", "这时", "这事"], 18: ["这是系统拼音", "这是", "这时", "这事"],
    ]
    static let more = ["者", "折", "哲", "遮", "浙", "辙"]
    static let pageSize = 5

    private(set) var input = ""
    private(set) var caret = 0
    private(set) var page = 0
    private(set) var highlighted = 0
    private var ascii = false
    private var pending: String?

    var lettersBeforeCaret: Int { caret }
    private var isWord: Bool { input == Self.word }

    private var all: [String] {
        guard !input.isEmpty else { return [] }
        let first = isWord ? Self.words[caret == 0 ? input.count : caret] ?? [] : [input]
        return first + Self.more.filter { !first.contains($0) }
    }

    private var preedit: (text: String, cursor: Int) {
        guard isWord else {
            let typed = Self.syllables.reduce(into: (shown: [String](), left: input)) { result, syllable in
                guard result.left.hasPrefix(syllable) else { return }
                result.shown.append(syllable)
                result.left.removeFirst(syllable.count)
            }
            let text = (typed.shown + (typed.left.isEmpty ? [] : [typed.left])).joined(separator: " ")
            return (text, caret == input.count ? text.count : caret)
        }
        let whole = Self.syllables.joined(separator: " ")
        if caret == 0 { return (whole, 0) }
        if caret == input.count { return (whole, whole.count) }
        let shown = Self.before[caret] ?? String(input.prefix(caret))
        return (shown + input.dropFirst(caret), shown.count)
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        if ascii || mask & RimeKey.releaseMask != 0 { return false }
        let composing = !input.isEmpty
        let alt = mask & RimeKey.altMask != 0
        switch keycode {
        case 0x61...0x7A:
            input.insert(Character(Unicode.Scalar(UInt8(keycode))), at: input.index(input.startIndex, offsetBy: caret))
            caret += 1
            first()
        case RimeKey.left where composing && alt: moveCaret(back: true)
        case RimeKey.right where composing && alt: moveCaret(back: false)
        case RimeKey.left where composing:
            caret = max(caret - 1, 0)
            first()
        case RimeKey.right where composing:
            caret = min(caret + 1, input.count)
            first()
        case RimeKey.home where composing, RimeKey.end where composing:
            if highlighted != 0 || page != 0 { first() } else { caret = keycode == RimeKey.home ? 0 : input.count }
        case RimeKey.down where composing: highlight(by: 1)
        case RimeKey.up where composing: highlight(by: -1)
        case RimeKey.pageDown where composing:
            if (page + 1) * Self.pageSize < all.count { (page, highlighted) = (page + 1, 0) }
        case RimeKey.pageUp where composing:
            if page > 0 { (page, highlighted) = (page - 1, 0) }
        case RimeKey.space where composing: _ = selectCandidate(onPage: highlighted)
        case 0x31...0x35 where composing: _ = selectCandidate(onPage: Int(keycode - 0x31))
        case RimeKey.returnKey where composing:
            emit(input)
            clear()
        case RimeKey.backSpace where composing:
            if caret > 0 {
                input.remove(at: input.index(input.startIndex, offsetBy: caret - 1))
                caret -= 1
            }
            first()
        case RimeKey.escape where composing: clear()
        default: return composing
        }
        return true
    }

    private func first() { (page, highlighted) = (0, 0) }

    private func clear() {
        (input, caret) = ("", 0)
        first()
    }

    private func moveCaret(back: Bool) {
        let stops = isWord ? Self.boundaries : [0, input.count]
        if back {
            caret = stops.last { $0 < caret } ?? stops.last { $0 < input.count } ?? 0
        } else {
            caret = stops.first { $0 > caret } ?? stops.first { $0 > 0 } ?? input.count
        }
        first()
    }

    private func highlight(by step: Int) {
        let index = page * Self.pageSize + highlighted + step
        guard all.indices.contains(index) else { return }
        (page, highlighted) = (index / Self.pageSize, index % Self.pageSize)
    }

    private func emit(_ text: String) { pending = (pending ?? "") + text }

    func takeCommit() -> String? {
        defer { pending = nil }
        return pending
    }

    func snapshot() -> EngineSnapshot {
        let shown = all.dropFirst(page * Self.pageSize).prefix(Self.pageSize)
        let (text, cursor) = preedit
        return EngineSnapshot(isComposing: !input.isEmpty, preedit: input.isEmpty ? "" : text, cursor: input.isEmpty ? 0 : cursor,
                              candidates: shown.enumerated().map { EngineCandidate(label: String($0.offset + 1), text: $0.element) },
                              highlighted: highlighted, pageNumber: page,
                              isLastPage: (page + 1) * Self.pageSize >= all.count, isAsciiMode: ascii)
    }

    func selectCandidate(onPage index: Int) -> Bool {
        let shown = Array(all.dropFirst(page * Self.pageSize).prefix(Self.pageSize))
        guard shown.indices.contains(index) else { return false }
        emit(shown[index])
        if caret >= input.count || caret == 0 {
            clear()
        } else {
            input.removeFirst(caret)
            caret = input.count
            first()
        }
        return true
    }

    func commitComposition() -> String? {
        guard !input.isEmpty else { return nil }
        emit(all.first ?? input)
        clear()
        return takeCommit()
    }

    var rawInput: String { input }
    func clearComposition() { clear() }
    func setAsciiMode(_ on: Bool) { ascii = on }
    func placeCaret(atLetter letter: Int) -> Bool { PinyinCaret.place(self, atLetter: letter) }
}
