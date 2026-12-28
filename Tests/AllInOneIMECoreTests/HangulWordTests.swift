import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct HangulWordTests {
    private static let codes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16,
        "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, ".": 47,
    ]

    private func composer(_ typed: String, custom: [CustomCommand] = []) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.hangulTables = PackData.hangul
        c.inputLanguages = [.korean, .english]
        c.commands = Command.catalog(custom)
        c.setInputMode(.korean)
        _ = c.handleKeyDown(FakeHost.at)
        type(typed, c)
        return c
    }

    private func type(_ text: String, _ c: Composer) {
        for letter in text {
            let event = letter == " " ? spaceKey : KeyEvent(keyCode: Self.codes[letter] ?? 0, characters: String(letter))
            _ = c.handleKeyDown(event)
        }
    }

    private let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")

    @Test func movingTheCaretKeepsTheHangul() {
        let c = composer("dusck")
        _ = c.handleKeyDown(left)
        #expect(c.draft == "@연차")
        type("s", c)
        #expect(c.markedText.contains("연ㄴ차"))
        _ = c.handleKeyDown(enterKey)
        #expect(c.draft == "@question 연ㄴ차")
    }

    @Test func aWordThatBeginsACommandsNameIsHangulOnceItEnds() {
        let c = composer("so dlfwjd", custom: [CustomCommand(name: "sonar", type: .prompt, prompt: "Ping.")])
        #expect(c.markedText.contains("내 일정"))
        _ = c.handleKeyDown(enterKey)
        #expect(c.draft == "@question 내 일정")
    }

    @Test func aClickKeepsTheSpaceBeforeTheLastSyllable() {
        let c = composer("tjfaud wha")
        _ = c.chooseRow(0)
        #expect(c.draft == "@question 설명 좀")
    }

    @Test func aWebAddressStaysInLetters() {
        let c = composer("github.com")
        #expect(c.oneAt?.text == "github.com")
        #expect(composer("dusck.").oneAt?.text == "연차.")
        #expect(composer("github.com dkssud").markedText.hasSuffix("github.com 안녕"))
    }

    @Test func nothingOfTheWordIsKeptOnceTheLineIsGone() {
        for leave in [{ _ = $0.appTookMarkedText() }, { _ = $0.handleKeyDown(escKey) }, { _ = $0.commitAsTyped() }] as [(Composer) -> Void] {
            let c = composer("dusck")
            #expect(c.markedText.contains("연차"))
            leave(c)
            #expect(c.draft.isEmpty && c.oneAt == nil && !c.markedText.contains("연") && c.hangul.isEmpty)
            _ = c.handleKeyDown(FakeHost.at)
            #expect(c.draft == "@" && !c.markedText.contains("연") && !c.markedText.contains("dusck"))
            type("dkssud", c)
            #expect(c.markedText.contains("안녕") && !c.markedText.contains("연"))
            _ = c.handleKeyDown(enterKey)
            #expect(c.draft == "@question 안녕")
        }
    }

    private func answered() throws -> Composer {
        let c = composer("dusck")
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("A.")]), isFinal: true, id: 1)
        try #require(c.isQuestionChat && c.typesRefine)
        return c
    }

    @Test func backspaceTakesTheSyllableBeforeTheFollowUpsPicture() throws {
        let c = try answered()
        c.replyState.followUp = .screenshot(.ready(ScreenText(lines: [])))
        type("ek", c)
        for left in ["ㄷ", ""] {
            _ = c.handleKeyDown(backspaceKey)
            #expect(c.refineLineShown.text == left && c.replyState.followUp != nil)
        }
        _ = c.handleKeyDown(backspaceKey)
        #expect(c.replyState.followUp == nil)
    }

    @Test func aSyllableOfTheFollowUpGoesWhereItsLineGoes() throws {
        let pasted = try answered()
        type("ek", pasted)
        _ = pasted.followUpPaste()
        #expect(pasted.refineText == "다" && pasted.hangul.isEmpty)
        let clicked = try answered()
        type("ek", clicked)
        _ = clicked.continueChat()
        #expect(clicked.refineHistory == ["다"] && clicked.hangul.isEmpty)
        let dropped = try answered()
        type("ek", dropped)
        dropped.dropNextQuestion()
        #expect(dropped.refineLine == nil && dropped.hangul.isEmpty)
        let closed = try answered()
        type("ek", closed)
        _ = closed.backToDraft()
        #expect(closed.hangul.isEmpty)
    }

    @Test func newTablesLeaveWhatWasTypedWhereItWasTyped() throws {
        let c = try answered(), draft = c.draft
        type("dkssud", c)
        c.hangulTables = HangulTables.none
        #expect(c.refineText == "안녕" && c.draft == draft && c.hangul.isEmpty)
        let word = composer("dusck")
        word.hangulTables = nil
        #expect(word.draft == "@연차" && word.markedText.contains("연차") && !word.markedText.contains("dusck"))
        let line = composer("dusck wha")
        line.hangulTables = HangulTables.none
        #expect(line.draft == "@연차 좀")
    }
}
