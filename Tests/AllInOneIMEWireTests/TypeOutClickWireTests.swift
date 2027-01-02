@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

@Suite struct TypeOutClickWireTests {
    typealias Field = TypeOutWireTests.Field

    private func outputs(_ frames: [EngineMessage]) -> [Output] {
        frames.flatMap { if case let .result(_, _, outputs) = $0 { outputs } else { [Output]() } }
    }

    private func clicked(_ before: String = "so: ", at typed: String = "Hel", then change: (Field) -> Void = { _ in }) -> Field {
        let field = Field(before)
        field.typeOut("Hello there")
        field.run { $0.text == before + typed }
        field.clicked.withLock { $0 = true }
        change(field)
        return field
    }

    private func settled(_ field: Field) -> String {
        field.run(5) { _ in false }
        #expect(field.session.typingOut == nil)
        return field.text
    }

    private func key(_ field: Field, _ vk: UInt16, _ text: String, told: Bool = true) -> [Output] {
        outputs(field.base.send(.keyDown(KeyFrame(
            sid: 1, t: 2000, key: WireKey(vk: vk, scan: 1, text: text, textIgnoringModifiers: text, modifiers: []),
            ctx: told ? field.context : nil))))
    }

    @Test(arguments: ["H", "Hel"])
    func aClickInTheSameFieldPutsTheRestInAMomentLater(_ typed: String) {
        let field = clicked(at: typed), commits = field.commits
        field.run(0.25) { _ in false }
        #expect(field.text == "so: " + typed && field.session.typingOut != nil)
        #expect(settled(field) == "so: Hello there" && field.commits == commits + 1)
    }

    @Test(arguments: [1, 3, 5])
    func theRestGoesWhereItWasThoughTheCaretIsFurtherUp(_ behind: Int) {
        let field = clicked { $0.behind = behind }
        #expect(settled(field) == "so: Hello there" && field.behind == 0)
    }

    @Test func theRestGoesWhereItWasThoughTheCaretIsFurtherOn() {
        let field = clicked { $0.text += " bye" }
        #expect(settled(field) == "so: Hello there bye")
    }

    @Test func textAfterTheTypedOneIsKept() {
        let field = clicked { ($0.text, $0.behind) = ($0.text + " bye", 6) }
        #expect(settled(field) == "so: Hello there bye" && field.behind == 4)
    }

    @Test(arguments: ["", "Password", "My Hel", "so: hel", "so: He"])
    func anotherFieldsTextTakesNothing(_ text: String) {
        #expect(settled(clicked { $0.text = text }) == text)
    }

    @Test func aFieldThatTellsNothingOrHasASelectionTakesNothing() {
        #expect(settled(clicked { $0.answers = false }) == "so: Hel")
        #expect(settled(clicked { $0.selected = 2 }) == "so: Hel")
    }

    @Test(arguments: ["\nbye", " \u{FFFC}bye"])
    func linesAndPicturesInBetweenStay(_ next: String) {
        let field = clicked { ($0.text, $0.behind) = ($0.text + next, 1) }
        #expect(settled(field) == "so: Hello there" + next)
    }

    @Test func aLongWayBackIsWalkedInParts() {
        let field = Field(), words = String(repeating: "one two three ", count: 20)
        field.typeOut(words)
        field.run { $0.text.count == 200 }
        field.clicked.withLock { $0 = true }
        field.behind = 130
        let commits = field.commits
        #expect(settled(field) == words && field.commits == commits + 1)
    }

    @Test(arguments: [0.1, 0.3, 1]) func aCaretThatWalksSlowlyIsWaitedFor(_ anArrowTakes: Double) {
        let field = clicked(at: "Hello th") { ($0.behind, $0.anArrowTakes) = (8, anArrowTakes) }, commits = field.commits
        field.run(15) { _ in false }
        #expect(field.text == "so: Hello there" && field.behind == 0 && field.commits == commits + 1)
        #expect(field.host.performed.count { $0.hasSuffix("moveCaret") } == 1)
    }

    @Test func capsLockDoesNotStopTheCaretOnItsWay() {
        let field = clicked { ($0.behind, $0.capsLock) = (2, true) }
        #expect(settled(field) == "so: Hello there")
    }

    @Test func aClickFarBehindTheTextDropsTheRest() {
        let field = clicked { $0.text += String(repeating: " bye", count: 60) }
        #expect(settled(field) == "so: Hel" + String(repeating: " bye", count: 60))
    }

    @Test func aCaretThatDoesNotWalkGetsNothingAndIsNotMovedAgain() {
        let field = clicked { ($0.behind, $0.takesArrows) = (2, false) }
        field.run(0.5) { _ in false }
        #expect(field.session.caretWalks)
        #expect(settled(field) == "so: Hel" && !field.session.caretWalks)
        #expect(field.host.performed.count { $0.hasSuffix("moveCaret") } == 1)
    }

    @Test(arguments: [0x58, 0x25] as [UInt16])
    func aKeyOfTheUsersWhileTheCaretWalksGivesTheRestUp(_ vk: UInt16) {
        let field = clicked { ($0.behind, $0.takesArrows) = (2, false) }
        field.run(0.5) { _ in false }
        field.apply(key(field, vk, vk == 0x58 ? "x" : ""))
        #expect(settled(field) == "so: Hel")
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func aFieldWithItsOwnLineBreaksStillGetsTheRest(_ newline: String) {
        let field = Field(), lines = "Dear all,\nthank you.\nBye"
        field.newline = newline
        field.typeOut(lines)
        field.run { $0.text.hasSuffix("thank") }
        field.clicked.withLock { $0 = true }
        #expect(settled(field) == lines.replacingOccurrences(of: "\n", with: newline))
    }

    @Test func aLineOfDashesIsNotTakenForOnePlaceEarlier() {
        let field = Field(), lines = "Title\n" + String(repeating: "-", count: 30) + "\nBody"
        field.newline = "\r\n"
        field.typeOut(lines)
        field.run { $0.text.hasSuffix(String(repeating: "-", count: 30)) }
        field.clicked.withLock { $0 = true }
        #expect(settled(field) == lines.replacingOccurrences(of: "\n", with: "\r\n"))
    }

    @Test func aTabAndASpaceThatDoesNotBreakAreNoObstacle() {
        let field = Field()
        field.typeOut("I will be there")
        field.run { $0.text == "I will" }
        field.clicked.withLock { $0 = true }
        field.text = "I\u{A0}will\tnext"
        #expect(settled(field) == "I\u{A0}will be there\tnext")
    }

    @Test(arguments: [0, 2, 9])
    func anOlderProgramsBoxTellsItsTextWhenAskedAndGetsTheRest(_ behind: Int) {
        let field = Field("so: ")
        field.isOldBox = true
        field.typeOut("Hello there")
        field.run { $0.text == "so: Hel" }
        field.clicked.withLock { $0 = true }
        field.behind = min(behind, 7)
        #expect(settled(field) == "so: Hello there")
    }

    @Test(arguments: [("ab", "", 7), ("a", "b", 7), ("x", "ab", 7), ("x", "a", nil), ("aba", "", nil), ("aba", "b", nil),
                      ("abxab", "", nil), ("xab", "ab", nil), ("ab", "ab", nil)] as [(String, String, Int?)])
    func whereTheTypedTextEndsIsReadAroundTheCaret(_ before: String, _ after: String, _ end: Int?) {
        let caret = end.map { $0 - after.utf16.count } ?? 5
        #expect(TypedBeforeClick.end(of: "ab", in: WireContext(sel: [caret, caret], before: before, after: after)) == end)
    }

    @Test(arguments: [0, 3, 5, 7])
    func aClickInWhatFollowsInAnOlderProgramsBoxPutsTheRestAtTheTypedEnd(_ behind: Int) {
        let field = Field("other")
        (field.isOldBox, field.behind) = (true, 5)
        field.typeOut("Hello there")
        field.run { $0.text == "Helother" }
        field.clicked.withLock { $0 = true }
        field.behind = behind
        #expect(settled(field) == "Hello thereother")
    }

    @Test func theTypedTextIsFoundBeforeTheCaretWhereItStandsOnce() {
        #expect(TypedBeforeClick.end(of: "ab", in: WireContext(sel: [7, 7], before: "x ab so", after: " on")) == 4)
        #expect(TypedBeforeClick.end(of: "ab", in: WireContext(sel: [7, 7], before: "x ab so", after: " ab")) == nil)
    }

    @Test func aFewLettersAwayFromTheCaretAreNotTrustedWhereOnlyAPartOfTheTextIsTold() {
        let long = "The quick brown fox jumps", rest = String(repeating: "-", count: 200)
        #expect(TypedBeforeClick.end(of: "ab", in: WireContext(sel: [9, 9], before: "x ab so", after: " on")) == nil)
        #expect(TypedBeforeClick.end(of: "ab", in: WireContext(sel: [7, 7], before: "x ab so", after: rest)) == nil)
        #expect(TypedBeforeClick.end(of: "ab", in: WireContext(sel: [9, 9], before: "so x ab", after: " on")) == 9)
        #expect(TypedBeforeClick.end(of: long, in: WireContext(sel: [28, 28], before: long + " so", after: rest)) == nil)
    }

    @Test(arguments: [0, 5])
    func leavingAnOlderProgramsBoxWhereTheSameWordStandsPutsTheRestInUnlessTheCaretMoved(_ behind: Int) throws {
        let field = Field("Hello. ")
        field.isOldBox = true
        field.typeOut("Hello there")
        field.run { $0.text.count > 7 }
        let (_, sent) = try #require(held(field)), typed = field.text
        field.behind = behind
        let rest = outputs(field.base.send(.blur(sid: 1, ctx: field.context)))
        #expect(rest.isEmpty == (behind != 0), "\(typed) then \(sent)")
        guard behind == 0 else { return }
        field.apply(sent + rest)
        #expect(field.text == "Hello. Hello there")
    }

    @Test func leavingAnOlderProgramsBoxBeforeTheFirstLetterIsInPutsTheWholeTextIn() throws {
        let field = Field("Hi there. ")
        field.isOldBox = true
        field.typeOut("Hello")
        let (_, sent) = try #require(held(field))
        field.apply(sent + outputs(field.base.send(.blur(sid: 1, ctx: field.context))))
        #expect(field.text == "Hi there. Hello")
    }

    @Test func aRowOfTheSameCharacterIsReadToItsEnd() {
        #expect(TypedBeforeClick.end(of: "---", in: WireContext(sel: [1, 1], before: "-", after: "-- -")) == 3)
        #expect(TypedBeforeClick.end(of: "--", in: WireContext(sel: [9, 9], before: "x-", after: "--")) == nil)
    }

    @Test(arguments: [1, 3], [false, true])
    func aRefusalIsTriedAgain(_ times: Int, _ refusesReads: Bool) {
        var refusals = times
        let field = clicked { field in
            if refusesReads { return field.readsRefused = times }
            field.refuses = { _ in
                refusals -= 1
                return refusals >= 0
            }
        }
        #expect(settled(field) == "so: Hello there")
    }

    @Test func aFieldThatRefusesAllIsLeftAlone() {
        #expect(settled(clicked { $0.refuses = { _ in true } }) == "so: Hel")
    }

    @Test(arguments: [0.0, 0.1])
    func aSecondResultMeanwhileIsNotMixedUpWithTheFirst(_ later: Double) {
        let field = clicked { $0.behind = 5 }
        field.run(later) { _ in false }
        field.typeOut("NEW")
        #expect(settled(field) == "soNEW: Hel")
    }

    @Test func aRefusedReadTellsNothing() throws {
        let field = clicked()
        field.run { $0.session.typingOut?.settles == true }
        let (read, _) = try #require(held(field))
        field.answer(read, ok: false, field.context)
        #expect(field.session.typingOut?.refusals == 1)
    }

    @Test func aRestRefusedOnlyAfterTheNextResultIsNotTypedAgain() throws {
        let field = clicked()
        field.run { $0.session.typingOut?.settles == true }
        let (read, _) = try #require(held(field))
        field.answer(read, ok: true, field.context)
        let (rest, outputs) = try #require(held(field))
        #expect(!outputs.isEmpty && field.session.typingOut == nil)
        field.typeOut("NEW")
        field.run()
        field.answer(rest, ok: false)
        #expect(settled(field) == "so: HelNEW")
    }

    @Test(arguments: [false, true])
    func aFieldFocusedAgainMeanwhileTakesNothing(_ tellsField: Bool) {
        let field = clicked()
        field.run(0.1) { _ in false }
        var other = field.session.field
        other.scopes = [1]
        _ = field.base.send(.focus(sid: 1, focus: tellsField ? 1 : 2, field: tellsField ? other : nil))
        #expect(settled(field) == "so: Hel")
    }

    @Test(arguments: ["", "Hel"], [false, true])
    func anotherFocusEndsTheTypingUnderWay(_ typed: String, _ tellsField: Bool) {
        let field = Field("so: ")
        field.typeOut("Hello there")
        if !typed.isEmpty { field.run { $0.text == "so: " + typed } }
        _ = field.base.send(.focus(sid: 1, focus: 2, field: tellsField ? field.session.field : nil))
        #expect(settled(field) == "so: " + typed)
    }

    @Test func aFieldThatTurnsPrivateMeanwhileTakesNothing() {
        let field = clicked()
        field.run(0.1) { _ in false }
        var hidden = field.session.field
        hidden.scopes = [WireField.privateScope]
        _ = field.base.send(.focus(sid: 1, focus: 2, field: hidden))
        #expect(settled(field) == "so: Hel")
    }

    @Test func aTypoUnderWayIsPutRightWhereItWas() {
        let words = "The quick brown fox jumps over the lazy dog near the river bank today"
        for stop in (0..<240).map({ 2 + $0 % 60 }) {
            let field = Field { $0.typeOutMistakes = true }
            field.typeOut(words)
            field.run { $0.commits >= stop }
            field.clicked.withLock { $0 = true }
            field.behind = min(2, field.text.count)
            #expect(settled(field) == words, "after \(stop)")
        }
    }

    @Test func aKeyPutsATypoUnderWayRightToo() {
        let words = "The quick brown fox jumps over the lazy dog near the river bank today"
        for stop in (0..<240).map({ 2 + $0 % 60 }) {
            let field = Field { $0.typeOutMistakes = true }
            field.typeOut(words)
            field.run { $0.commits >= stop }
            field.apply(key(field, 0x58, "x"))
            #expect(field.text == words, "after \(stop)")
            #expect(!field.host.learned.typosOff(in: field.session.field.app))
        }
    }

    enum Way: CaseIterable { case presses, leaves, tells }

    @Test(arguments: Way.allCases)
    func aTypoIsPutRightThoughTheLastPushIsStillOnItsWay(_ way: Way) throws {
        let words = "The quick brown fox jumps over the lazy dog near the river bank today"
        for stop in (0..<240).map({ 2 + $0 % 60 }) {
            let field = Field { $0.typeOutMistakes = true }
            field.typeOut(words)
            field.run { $0.commits >= stop }
            guard let (push, sent) = held(field) else { continue }
            if way == .tells { field.apply(sent) }
            let rest = way == .leaves ? outputs(field.base.send(.blur(sid: 1))) : key(field, 0x58, "x")
            field.apply(way == .tells ? rest : sent + rest)
            field.answer(push, ok: true)
            #expect(field.text == words, "after \(stop)")
            #expect(!field.host.learned.typosOff(in: field.session.field.app))
        }
    }

    private func held(_ field: Field) -> (UInt32, [Output])? {
        for _ in 0..<100 {
            field.base.engine.clock.advance(by: 0.01)
            field.base.engine.runUntilIdle()
            for push in field.base.engine.takePushes(for: field.base.connection) {
                guard let frame = try? WireJSON.decode(EngineFrame.self, from: push), case let .apply(_, _, sent) = frame.message
                else { continue }
                return (frame.id, sent)
            }
        }
        return nil
    }

    @Test(arguments: [0.0, 0.1])
    func aKeyPutsTheRestInFirstWhereTheCaretStillIs(_ later: Double) {
        let field = clicked()
        field.run(later) { _ in false }
        field.apply(key(field, 0x58, "x"))
        #expect(field.text == "so: Hello there" && field.session.typingOut == nil)
    }

    @Test(arguments: [false, true])
    func aKeyElsewhereOrEscGivesTheRestUp(_ escapes: Bool) {
        let field = clicked { $0.behind = escapes ? 0 : 2 }
        field.run(0.1) { _ in false }
        field.apply(escapes ? key(field, 0x1B, "") : key(field, 0x58, "x"))
        #expect(settled(field) == "so: Hel")
    }

    @Test(arguments: [0.0, 0.1], [0, 2])
    func leavingAfterAClickInTheTextPutsNothingThere(_ later: Double, _ behind: Int) {
        let field = clicked()
        field.run(later) { _ in false }
        field.behind = behind
        field.apply(outputs(field.base.send(.blur(sid: 1, ctx: field.context))))
        #expect(settled(field) == (behind == 0 ? "so: Hello there" : "so: Hel"))
    }

    enum Unknown: CaseIterable { case selection, otherText, tooFar }

    @Test(arguments: Unknown.allCases, [false, true])
    func leavingRightAfterAClickPutsNothingWhereThePlaceIsNotKnown(_ why: Unknown, _ isOldBox: Bool) {
        let field = clicked { $0.isOldBox = isOldBox }
        switch why {
        case .selection: field.selected = 2
        case .otherText: field.text = "My notes"
        case .tooFar: field.text += String(repeating: " bye", count: 60)
        }
        let text = field.text
        field.apply(outputs(field.base.send(.blur(sid: 1, ctx: field.context))))
        #expect(settled(field) == text)
    }

    @Test(arguments: [false, true])
    func leavingByAClickElsewherePutsTheRestInThoughTheFieldTellsNothing(_ tellsPlaces: Bool) {
        let field = clicked()
        var told = field.context
        (told.after, told.before) = (nil, tellsPlaces ? told.before : "")
        if !tellsPlaces { told.sel = nil }
        field.apply(outputs(field.base.send(.blur(sid: 1, ctx: told))))
        #expect(field.text == "so: Hello there")
    }

    @Test(arguments: ["so: ", "so: Hel", "so: “Hel"])
    func leavingByAClickElsewherePutsTheRestInWhereTheCaretIsAsLastTold(_ text: String) throws {
        let field = Field("so: ")
        field.typeOut("Hello there")
        if text != "so: " { field.run { $0.text == "so: Hel" } }
        field.clicked.withLock { $0 = true }
        field.text = text
        if text != "so: Hel" { field.session.context = field.context }
        field.apply(outputs(field.base.send(.blur(sid: 1, ctx: field.context))))
        #expect(field.text == text + "Hello there".dropFirst(text == "so: " ? 0 : 3))
    }

    @Test(arguments: [([0, 3], "", "so:"), (nil, "", "Hel"), ([2, 2], "so", ""), ([5, 5], "", "")] as [([Int]?, String, String)])
    func aPlaceToldWithoutWhatFollowsItCountsOnLeaving(_ sel: [Int]?, _ before: String, _ selected: String) {
        let field = clicked()
        var told = field.context
        (told.after, told.before, told.sel, told.selText) = (nil, before, sel, selected)
        field.apply(outputs(field.base.send(.blur(sid: 1, ctx: told))))
        #expect(settled(field) == "so: Hel")
    }

    @Test func leavingByAClickElsewhereIsNotTakenForAMoveToTheSameWordEarlier() throws {
        let field = Field("Hello. ")
        field.isOldBox = true
        field.typeOut("Hello there")
        field.run { $0.text.count > 7 }
        let (_, sent) = try #require(held(field))
        field.clicked.withLock { $0 = true }
        field.apply(sent + outputs(field.base.send(.blur(sid: 1, ctx: field.context))))
        #expect(field.text == "Hello. Hello there")
    }

    @Test func leavingWhileALetterIsOnItsWayPutsNothingWhereTheClickWas() throws {
        let field = clicked()
        field.clicked.withLock { $0 = false }
        _ = try #require(held(field))
        field.behind = 2
        field.apply(outputs(field.base.send(.blur(sid: 1, ctx: field.context))))
        #expect(field.text == "so: Hel")
    }

    @Test(arguments: [0, 2])
    func aLetterRefusedForAClickIsNotTypedThere(_ behind: Int) throws {
        let field = clicked()
        field.clicked.withLock { $0 = false }
        let (push, _) = try #require(held(field))
        field.behind = behind
        field.answer(push, ok: false, reason: "clicked")
        #expect(settled(field) == "so: Hello there")
    }

    @Test(arguments: [0.0, 0.1])
    func leavingTheFieldPutsTheRestIn(_ later: Double) {
        let field = clicked()
        field.run(later) { _ in false }
        field.apply(outputs(field.base.send(.blur(sid: 1))))
        #expect(settled(field) == "so: Hello there")
    }
}
