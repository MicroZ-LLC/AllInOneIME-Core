import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private final class RowsEngine: PinyinEngine {
    static let size = 5
    let pageCount: Int
    var language = Language.chinese
    private(set) var input = ""
    private(set) var page = 0
    private(set) var highlighted = 0
    private(set) var cursor = 0
    private var picked = ""
    private var covered = 0
    private var commit: String?

    init(pages: Int = 7) { pageCount = pages }

    static func text(_ page: Int, _ place: Int) -> String {
        String(Character(Unicode.Scalar(UInt32(0x4E00 + page * size + place))!))
    }

    static func texts(_ page: Int) -> [String] { (0..<size).map { text(page, $0) } }

    private var rest: String { String(input.dropFirst(covered)) }

    private func shown(_ number: Int, highlighted: Int) -> EngineSnapshot {
        guard !input.isEmpty else { return .empty }
        return EngineSnapshot(
            isComposing: true, preedit: picked + rest, cursor: picked.count + max(cursor - covered, 0),
            candidates: (0..<Self.size).map { EngineCandidate(label: String($0 + 1), text: Self.text(number, $0)) },
            highlighted: highlighted, pageNumber: number, isLastPage: number == pageCount - 1)
    }

    func snapshot() -> EngineSnapshot { shown(page, highlighted: highlighted) }

    func candidatePage(_ number: Int) -> EngineSnapshot? {
        !input.isEmpty && (0..<pageCount).contains(number) ? shown(number, highlighted: 0) : nil
    }

    func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        if (0x61...0x7A).contains(keycode), mask == 0 {
            input.append(Character(Unicode.Scalar(UInt8(keycode))))
            (page, highlighted, cursor) = (0, 0, input.count)
            return true
        }
        guard !input.isEmpty else { return false }
        switch keycode {
        case RimeKey.pageDown, 0x3D:
            if page < pageCount - 1 { (page, highlighted) = (page + 1, 0) }
        case RimeKey.pageUp, 0x2D:
            if page > 0 { (page, highlighted) = (page - 1, 0) }
        case RimeKey.down:
            if highlighted < Self.size - 1 { highlighted += 1 } else if page < pageCount - 1 { (page, highlighted) = (page + 1, 0) }
        case RimeKey.up:
            if highlighted > 0 { highlighted -= 1 } else if page > 0 { (page, highlighted) = (page - 1, Self.size - 1) }
        case 0x31...0x35: _ = selectCandidate(onPage: Int(keycode - 0x31))
        case RimeKey.space: _ = selectCandidate(onPage: highlighted)
        case RimeKey.returnKey: (commit, input) = (input, "")
        case RimeKey.escape: clearComposition()
        case RimeKey.backSpace:
            input.removeLast()
            (page, highlighted, cursor) = (0, 0, input.count)
        case RimeKey.left: cursor = max(cursor - 1, 0)
        case RimeKey.right: cursor = min(cursor + 1, input.count)
        case RimeKey.home: cursor = 0
        default: break
        }
        return true
    }

    func selectCandidate(onPage index: Int) -> Bool {
        guard !input.isEmpty, (0..<Self.size).contains(index) else { return false }
        let text = Self.text(page, index)
        if covered == 0, input.hasSuffix("a"), input.count > 1 {
            (picked, covered) = (text, input.count - 1)
        } else {
            commit = picked + text
            clearComposition()
        }
        (page, highlighted) = (0, 0)
        return true
    }

    func deleteCandidate(onPage index: Int) -> Bool { !input.isEmpty && (0..<Self.size).contains(index) }

    func placeCaret(atLetter letter: Int) -> Bool {
        cursor = min(max(letter, 0), input.count)
        return true
    }

    func takeCommit() -> String? {
        defer { commit = nil }
        return commit
    }

    func commitComposition() -> String? { nil }
    var rawInput: String { input }
    func clearComposition() { (input, picked, covered, page, highlighted, cursor) = ("", "", 0, 0, 0, 0) }
    func setAsciiMode(_ on: Bool) {}
}

private let leftKey = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
private let rightKey = KeyEvent(keyCode: VirtualKey.right, characters: "\u{F703}")
private let controlDelete = KeyEvent(keyCode: VirtualKey.forwardDelete, characters: "\u{F728}", modifiers: .control)
private let atKey = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)

private final class Typing {
    let engine: RowsEngine
    let composer: Composer

    init(pages: Int = 7, horizontal: Bool = true, removed: [String] = [], typed: String = "shi") {
        engine = RowsEngine(pages: pages)
        composer = Composer(engine: engine, actionKey: .enter)
        composer.horizontalCandidates = horizontal
        composer.removedCandidates = removed
        type(typed)
    }

    func type(_ text: String) {
        for character in text { _ = composer.handleKeyDown(k(String(character))) }
    }

    @discardableResult
    func press(_ keys: KeyEvent...) -> [String] {
        keys.flatMap { commits(composer.handleKeyDown($0)) }
    }

    func press(_ key: KeyEvent, times: Int) {
        for _ in 0..<times { _ = composer.handleKeyDown(key) }
    }

    var expanded: Bool { composer.candidatesExpanded }
    var state: EngineSnapshot { composer.engineState }
    var window: [Int] { composer.candidateRows?.pages.map(\.pageNumber) ?? [] }
    var current: Int? { composer.candidateRows?.current }
    var model: PanelModel { model("en") }
    func model(_ language: String) -> PanelModel { PanelPresenter(config: .default, language: language).model(for: composer) }
    var highlightedText: String? {
        state.candidates.indices.contains(state.highlighted) ? state.candidates[state.highlighted].text : nil
    }
}

@Suite("↓ opens five rows of candidates", MacTerms())
struct CandidateRowsAcceptanceTests {
    @Test func downOpensFiveRowsWithTheHighlightOnTheSecond() {
        let t = Typing()
        #expect(!t.expanded && t.composer.candidateRows == nil)
        t.press(downKey)
        #expect(t.expanded && t.window == [0, 1, 2, 3, 4] && t.current == 1)
        #expect(t.engine.page == 1 && t.engine.highlighted == 0 && t.state.pageNumber == 1)
        #expect(t.composer.candidateRows?.pages.map { $0.candidates.map(\.text) } == (0..<5).map(RowsEngine.texts))
        #expect(CandidateRows.shown == 5)
    }

    @Test func theWindowMovesWithTheHighlight() {
        let t = Typing()
        t.press(downKey, times: 4)
        #expect(t.window == [0, 1, 2, 3, 4] && t.current == 4)
        t.press(downKey)
        #expect(t.window == [1, 2, 3, 4, 5] && t.current == 4 && t.state.pageNumber == 5)
        t.press(downKey, times: 3)
        #expect(t.window == [2, 3, 4, 5, 6] && t.current == 4 && t.state.pageNumber == 6, "nothing below the last")
        t.press(upKey, times: 4)
        #expect(t.window == [2, 3, 4, 5, 6] && t.current == 0)
        t.press(upKey, times: 2)
        #expect(t.window == [0, 1, 2, 3, 4] && t.current == 0 && t.state.pageNumber == 0)
        #expect(t.press(upKey).isEmpty)
        #expect(t.expanded && t.window == [0, 1, 2, 3, 4] && t.state.pageNumber == 0)
    }

    @Test func leftAndRightCrossRowsAndNeverMoveTheCaret() {
        let t = Typing()
        t.press(downKey)
        t.press(rightKey, times: 4)
        #expect(t.state.pageNumber == 1 && t.state.highlighted == 4)
        t.press(rightKey)
        #expect(t.expanded && t.state.pageNumber == 2 && t.state.highlighted == 0 && t.current == 2)
        t.press(leftKey)
        #expect(t.state.pageNumber == 1 && t.state.highlighted == 4 && t.current == 1)
        t.press(upKey)
        t.press(leftKey, times: 8)
        let caret = t.engine.cursor
        #expect(t.expanded && t.state.pageNumber == 0 && t.state.highlighted == 0 && caret == 3)
        t.press(leftKey)
        #expect(t.engine.cursor == 3 && t.state.highlighted == 0 && t.state.pageNumber == 0, "the first cell: nothing")
        t.press(escKey, leftKey)
        #expect(!t.expanded && t.engine.cursor < 3, "collapsed again, ← moves the caret")
    }

    @Test(arguments: [(1, 0), (3, 2), (5, 4)])
    func aDigitPicksInTheHighlightedRow(_ digit: Int, _ place: Int) {
        let t = Typing()
        t.press(downKey, downKey)
        #expect(t.expanded)
        #expect(t.press(k(String(digit))) == [RowsEngine.text(2, place)])
        #expect(!t.expanded && t.composer.candidateRows == nil && !t.state.isComposing)
    }

    @Test func spacePutsInTheHighlightedCell() {
        let t = Typing()
        t.press(downKey, rightKey, rightKey)
        #expect(t.expanded)
        #expect(t.press(spaceKey) == [RowsEngine.text(1, 2)])
        #expect(!t.expanded)
    }

    @Test func escGoesBackToOneRowKeepingThePlace() {
        let t = Typing()
        t.press(downKey, downKey, rightKey)
        #expect(t.expanded)
        #expect(t.press(escKey).isEmpty)
        #expect(!t.expanded && t.composer.candidateRows == nil && t.engine.rawInput == "shi")
        #expect(t.state.pageNumber == 2 && t.state.highlighted == 1 && t.state.isComposing)
        t.press(escKey)
        #expect(!t.state.isComposing && t.engine.rawInput == "")
    }

    @Test func aLetterOrBackspaceMakesItOneRowAgain() {
        for (key, typed) in [(k("a"), "shia"), (backspaceKey, "sh")] {
            let t = Typing()
            t.press(downKey)
            #expect(t.expanded)
            t.press(key)
            #expect(!t.expanded && t.composer.candidateRows == nil && t.engine.rawInput == typed)
            t.press(downKey)
            #expect(t.expanded && t.window == [0, 1, 2, 3, 4] && t.current == 1, "it opens again")
        }
    }

    @Test func pickingPartOfThePinyinMakesItOneRowAgain() {
        let t = Typing(typed: "shia")
        t.press(downKey)
        #expect(t.expanded)
        #expect(t.press(spaceKey).isEmpty)
        #expect(t.state.isComposing && !t.expanded && t.composer.candidateRows == nil)
    }

    @Test(arguments: ["=", "wheel"])
    func pageKeysStayCollapsedAndMoveOneRowOnceExpanded(_ kind: String) {
        let t = Typing()
        func turn() { if kind == "=" { t.press(k("=")) } else { _ = t.composer.wheel(by: 1) } }
        turn()
        #expect(t.state.pageNumber == 1 && !t.expanded)
        t.press(downKey)
        #expect(t.expanded && t.window == [1, 2, 3, 4, 5] && t.current == 1, "the page shown is the top row")
        turn()
        #expect(t.expanded && t.state.pageNumber == 3 && t.current == 2)
        if kind == "=" { t.press(k("-")) } else { _ = t.composer.wheel(by: -1) }
        #expect(t.expanded && t.state.pageNumber == 2 && t.current == 1)
    }

    @Test func nearTheEndOnlyTheRowsThereAreAreShown() {
        let t = Typing()
        t.press(k("="), times: 5)
        t.press(downKey)
        #expect(t.expanded && t.window == [5, 6] && t.current == 1)
        let last = Typing()
        last.press(k("="), times: 6)
        last.press(downKey)
        #expect(!last.expanded && last.state.pageNumber == 6)
        let three = Typing(pages: 3)
        three.press(downKey)
        #expect(three.expanded && three.window == [0, 1, 2])
    }

    @Test func aPageWithEverythingRemovedIsLeftOut() {
        let t = Typing(removed: RowsEngine.texts(1))
        t.press(downKey)
        #expect(t.expanded && t.window == [0, 2, 3, 4, 5] && t.current == 1 && t.state.pageNumber == 2)
        t.press(upKey)
        #expect(t.state.pageNumber == 0 && t.current == 0)
    }

    @Test func manyRemovedPagesNeverShowARowTheEngineIsNotOn() throws {
        let t = Typing(pages: 12, removed: (1...6).flatMap(RowsEngine.texts))
        t.press(downKey)
        let rows = try #require(t.composer.candidateRows)
        try #require(rows.pages.indices.contains(rows.current))
        #expect(rows.pages[rows.current].candidates.map(\.text) == t.state.candidates.map(\.text))
        #expect(rows.pages.allSatisfy { !$0.candidates.isEmpty })
    }

    @Test func aClickOnAnyCellPicksIt() {
        let t = Typing()
        t.press(downKey)
        #expect(t.expanded)
        #expect(commits(t.composer.pickClicked(3 * 5 + 1)) == [RowsEngine.text(3, 1)])
        #expect(!t.state.isComposing && !t.expanded)
    }

    @Test func aClickAboveTheHighlightedRowCountsFromTheTop() {
        let t = Typing()
        t.press(downKey, downKey, downKey, downKey, downKey)
        #expect(t.window == [1, 2, 3, 4, 5])
        #expect(commits(t.composer.pickClicked(2)) == [RowsEngine.text(1, 2)])
    }

    @Test func controlDeleteRemovesTheHighlightedCellAndStaysOpen() {
        let t = Typing()
        t.press(downKey, rightKey)
        let gone = RowsEngine.text(1, 1)
        #expect(t.highlightedText == gone)
        t.press(controlDelete)
        #expect(t.expanded && t.composer.removedCandidates.contains(gone))
        #expect(!t.model.rows.map(\.text).contains(gone) && t.model.rows.count == 24)
        #expect(t.model.lines == [0..<5, 5..<9, 9..<14, 14..<19, 19..<24])
    }

    @Test func aControlClickRemovesACellInAnotherRow() {
        let t = Typing()
        t.press(downKey)
        _ = t.composer.deleteClicked(3 * 5 + 2)
        #expect(t.composer.removedCandidates == [RowsEngine.text(3, 2)])
        #expect(t.expanded && t.state.isComposing)
    }

    @Test func withOnePageNothingOpens() {
        let t = Typing(pages: 1)
        t.press(downKey)
        #expect(!t.expanded && t.composer.candidateRows == nil && t.state.pageNumber == 0 && t.state.isComposing)
    }

    @Test func theColumnLayoutIsUnchanged() {
        let t = Typing(horizontal: false)
        t.press(downKey)
        #expect(!t.expanded && t.state.pageNumber == 0 && t.state.highlighted == 1)
        t.press(rightKey)
        #expect(!t.expanded && t.state.pageNumber == 1)
        #expect(t.model.lines.isEmpty && t.model.line == nil)
    }

    @Test func switchingToTheColumnLayoutCollapses() {
        let t = Typing()
        t.press(downKey)
        #expect(t.expanded)
        t.composer.horizontalCandidates = false
        #expect(!t.expanded && t.composer.candidateRows == nil)
    }

    @Test func hindiNeverOpens() {
        let engine = RowsEngine()
        engine.language = .hindi
        let c = Composer(engine: engine, actionKey: .enter)
        c.horizontalCandidates = true
        for character in "shi" { _ = c.handleKeyDown(k(String(character))) }
        _ = c.handleKeyDown(downKey)
        #expect(!c.candidatesExpanded && c.candidateRows == nil)
    }

    @Test func afterTheMagicKeyTheRowsOpenAsInNormalTyping() throws {
        let c = Composer(engine: RowsEngine(), voiceEnabled: false, actionKey: .enter)
        c.commands = Command.builtins
        c.horizontalCandidates = true
        _ = c.handleKeyDown(atKey)
        for character in "shi" { _ = c.handleKeyDown(k(String(character))) }
        try #require(c.oneAt != nil && c.engineState.isComposing)
        let t = Typing()
        for key in [downKey, rightKey] {
            _ = c.handleKeyDown(key)
            t.press(key)
            #expect(c.candidatesExpanded && c.candidateRows == t.composer.candidateRows && c.engineState == t.state)
        }
        #expect(c.candidateRows?.current == 1 && c.oneAt != nil && c.oneAtHighlighted == 0)
        let shown = PanelPresenter(config: .default, language: "en").model(for: c).shown
        #expect(shown.rows == t.model.rows && shown.lines == t.model.lines && shown.highlighted == t.model.highlighted)
    }

    @Test func aFollowUpLineNeverOpens() throws {
        let c = Composer(engine: RowsEngine(), actionKey: .enter)
        c.horizontalCandidates = true
        c.setInputMode(.english)
        _ = c.handleKeyDown(atKey)
        _ = c.handleKeyDown(k("i"))
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        for character in "hello" { _ = c.handleKeyDown(k(String(character))) }
        _ = c.handleKeyDown(enterKey)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("Hi."), CandidateLine("Howdy.")]), isFinal: true, id: 1)
        try #require(c.canRefine)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        for character in "shi" { _ = c.handleKeyDown(k(String(character))) }
        try #require(c.refineIsComposing)
        _ = c.handleKeyDown(downKey)
        #expect(!c.candidatesExpanded && c.candidateRows == nil)
    }

    @Test func aCommandsDraftOpensTheSame() {
        let c = Composer(engine: RowsEngine(), actionKey: .enter)
        c.commands = Command.builtins
        c.horizontalCandidates = true
        _ = c.handleKeyDown(atKey)
        for character in "imp" { _ = c.handleKeyDown(k(String(character))) }
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        for character in "shi" { _ = c.handleKeyDown(k(String(character))) }
        _ = c.handleKeyDown(downKey)
        #expect(c.candidatesExpanded && c.candidateRows?.current == 1)
    }

    @Test func thePanelNumbersOnlyTheHighlightedRow() {
        let t = Typing()
        #expect(t.model.lines.isEmpty && t.model.line == nil && t.model.rows.count == 5)
        t.press(downKey, rightKey, rightKey)
        let model = t.model
        #expect(model.horizontal && model.rows.map(\.text) == (0..<5).flatMap(RowsEngine.texts))
        #expect(model.lines == [0..<5, 5..<10, 10..<15, 15..<20, 20..<25] && model.line == 1)
        #expect(model.highlighted == 7)
        #expect(model.rows.map(\.label) == (0..<25).map { (5..<10).contains($0) ? String($0 - 4) : "" })
        #expect(model.detail == "page 2" && model.footer == "← → move · Esc less")
        #expect(t.model("zh-Hans").footer == "← → 移动 · Esc 收起")
        t.press(escKey)
        #expect(t.model.lines.isEmpty && t.model.line == nil && t.model.rows.count == 5)
        #expect(t.model.footer != "← → move · Esc less")
    }

    @Test func theFirstPageOfAClosedRowSaysDownOpensMore() {
        let t = Typing()
        #expect(t.model.detail == "↓ more" && t.model("zh-Hans").detail == "↓ 更多")
        t.press(KeyEvent(keyCode: 0x18, characters: "="))
        #expect(!t.expanded && t.model.detail == "page 2", "a later page says which it is")
    }

    @Test func whereDownOpensNothingThePageIsSaidAsBefore() {
        #expect(Typing(horizontal: false).model.detail == "page 1", "a vertical list")
        #expect(Typing(pages: 1).model.detail == nil, "one page only")
        let english = Typing(typed: "")
        english.engine.language = .english
        english.type("shi")
        #expect(english.model.detail == "page 1", "\(english.model.detail ?? "-")")
    }

    @Test(arguments: [true, false])
    func downMoreIsSaidOnlyWhileKeyHintsAreOn(_ hints: Bool) async {
        await withInterfaceLanguage("en") {
            var config = Config.default
            config.candidateLayout = .horizontal
            config.keyHints = hints
            let fixed = config
            var services = SessionServices(loadSettings: { fixed })
            services.levelOne = { .engine(RowsEngine()) }
            let host = FakeHost(services: services, composer: Composer())
            host.focus()
            host.type("shi")
            #expect(host.panel?.horizontal == true)
            #expect(host.panel?.detail == (hints ? "↓ more" : "page 1"), "\(host.panel?.detail ?? "-")")
        }
    }

    private func turned(_ engine: PinyinEngine, to page: Int) -> EngineSnapshot {
        while engine.snapshot().pageNumber < page { _ = engine.processKey(RimeKey.pageDown, mask: 0) }
        while engine.snapshot().pageNumber > page { _ = engine.processKey(RimeKey.pageUp, mask: 0) }
        return engine.snapshot()
    }

    private func readsEveryPageWithoutMoving(_ engine: PinyinEngine, pages: Int) {
        for character in "shi" { _ = engine.processKey(Int32(character.asciiValue!), mask: 0) }
        for stand in [0, 2] {
            _ = turned(engine, to: stand)
            _ = engine.processKey(RimeKey.down, mask: 0)
            let before = engine.snapshot()
            let read = (0..<pages).map { engine.candidatePage($0) }
            #expect(engine.candidatePage(pages) == nil && engine.candidatePage(-1) == nil)
            #expect(engine.snapshot() == before && engine.rawInput == "shi" && engine.takeCommit() == nil)
            for (number, page) in read.enumerated() {
                let seen = turned(engine, to: number)
                #expect(page?.candidates.map(\.text) == seen.candidates.map(\.text), "page \(number) from page \(stand)")
                #expect(page?.pageNumber == number && page?.isLastPage == seen.isLastPage)
            }
        }
    }

    @Test func ownWordsAndRemovedCandidatesComeOutAlikeOnEveryPage() {
        let engine = EnglishWordsEngine(base: RowsEngine(), dictionary: EnglishDictionary([]), words: ["Shiro"],
                                        removedCandidates: [RowsEngine.text(0, 1), RowsEngine.text(3, 2)])
        readsEveryPageWithoutMoving(engine, pages: 7)
        #expect(turned(engine, to: 0).candidates.map(\.text).contains("Shiro"), "the control")
    }

    @Test func aTextReplacementComesOutOnTheFirstPageOnly() {
        let level = EnglishWordsEngine(base: RowsEngine(), dictionary: EnglishDictionary([]))
        let engine = TextReplacementsEngine(base: level) { ["shi": "Example phrase"] }
        readsEveryPageWithoutMoving(engine, pages: 7)
        #expect(turned(engine, to: 0).candidates.count == 6, "the control")
        #expect(engine.candidatePage(1)?.candidates.count == 5)
    }

    @Test func anEngineThatCannotShowOtherPagesSaysSo() {
        let engine = FakeEngine()
        _ = engine.processKey(0x77, mask: 0)
        #expect(engine.candidatePage(0) == nil && engine.candidatePage(1) == nil)
    }

    @Test func noCellOfOneRowStandsInAnother() {
        let sizes = Array(repeating: CGSize(width: 50, height: 30), count: 10)
        let frames = CandidateLayout.lines(sizes, lines: [0..<3, 3..<5, 5..<10], spacing: 2, lineSpacing: 4, maxWidth: 600)
        #expect(frames.map(\.origin) == [
            CGPoint(x: 0, y: 0), CGPoint(x: 52, y: 0), CGPoint(x: 104, y: 0),
            CGPoint(x: 0, y: 34), CGPoint(x: 52, y: 34),
            CGPoint(x: 0, y: 68), CGPoint(x: 52, y: 68), CGPoint(x: 104, y: 68), CGPoint(x: 156, y: 68), CGPoint(x: 208, y: 68),
        ])
        #expect(frames.map(\.size) == sizes)
    }

    @Test func aWideRowWrapsAndPushesTheNextDown() {
        let sizes = Array(repeating: CGSize(width: 100, height: 30), count: 7)
        let frames = CandidateLayout.lines(sizes, lines: [0..<5, 5..<7], spacing: 2, lineSpacing: 4, maxWidth: 320)
        #expect(frames.map(\.origin) == [
            CGPoint(x: 0, y: 0), CGPoint(x: 102, y: 0), CGPoint(x: 204, y: 0),
            CGPoint(x: 0, y: 34), CGPoint(x: 102, y: 34),
            CGPoint(x: 0, y: 68), CGPoint(x: 102, y: 68),
        ])
    }

    @Test(arguments: [0.0, 5, 7, 9])
    func onlyTheHighlightedRowIsMagnified(_ highlighted: Double) {
        let line = Int(highlighted) / 5 * 5..<Int(highlighted) / 5 * 5 + 5
        for index in 0..<15 {
            let scale = RowMagnification.scale(index: index, highlighted: highlighted, line: line)
            let expected = line.contains(index) ? RowMagnification.scale(distance: Double(index) - highlighted) : 1
            #expect(scale == expected, "cell \(index)")
        }
    }

    @Test func withoutRowsTheMagnifyingIsAsToday() {
        for index in 0..<8 {
            #expect(RowMagnification.scale(index: index, highlighted: 3, line: nil) == RowMagnification.scale(distance: Double(index) - 3))
        }
    }
}

extension CandidateRowsAcceptanceTests {
    @Test(arguments: ["shi", "re"], [false, true])
    func theWheelTurnsTheCandidatesOnScreenAfterTheMagicKeyToo(letters: String, rowsOpen: Bool) async throws {
        guard !rowsOpen || letters == "shi" else { return }
        try await withInterfaceLanguage("en") {
            func field() -> FakeHost {
                var config = Config.default
                config.uiLanguage = "en"
                let fixed = config
                var services = SessionServices(loadSettings: { fixed })
                services.levelOne = { .engine(RowsEngine(pages: 3)) }
                let host = FakeHost(services: services)
                host.focus()
                host.composer.setInputMode(.chinese)
                return host
            }
            let magic = field(), plain = field()
            magic.press(FakeHost.at)
            for host in [magic, plain] {
                host.type(letters)
                if rowsOpen { host.press(FakeHost.down) }
            }
            let rows = magic.composer.oneAtRows
            try #require(rows.count > 1 && magic.composer.engineState.isComposing, "the premise: \(rows.map(\.id))")
            for steps in [-1, 1, 1, 1, -1, 3, -3, -1] {
                for host in [magic, plain] { host.send(.scroll(steps)) }
                let shown = try #require(magic.panel?.shown), usual = try #require(plain.panel?.shown)
                #expect(shown.rows.map(\.text) == usual.rows.map(\.text) && shown.highlighted == usual.highlighted,
                        "\(steps): \(shown.rows.map(\.text)), usual \(usual.rows.map(\.text))")
                #expect(shown.lines == usual.lines && magic.composer.engineState == plain.composer.engineState, "\(steps)")
                #expect(magic.composer.oneAtHighlighted == 0, "\(steps): the hidden list moved")
            }
            #expect(magic.document.isEmpty && !magic.composer.isLevelTwo, "\(magic.document)")
        }
    }
}
