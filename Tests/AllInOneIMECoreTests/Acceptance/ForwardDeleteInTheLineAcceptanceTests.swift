import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

struct ForwardDeleteInTheLineAcceptanceTests {
    typealias Line = RequestSpacesAcceptanceTests.Line

    static let forwardDelete = EnglishModeWordsTests.forwardDelete
    static let left = PinyinCaretDisplayAcceptanceTests.left
    static let shiftLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .shift)
    static let commandZ = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)
    static let commandShiftZ = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: [.command, .shift])
    static let emoji = ["👩🏽‍💻", "👨‍👩‍👧‍👦", "🇨🇦", "❤️", "👍🏽", "1️⃣", "e\u{301}"]

    @Test func theCharacterAfterTheCaretGoes() {
        var line = LineEditor("abcd")
        line.placeCaret(at: 1)
        let first = line.deleteForward()
        #expect(first && line.text == "acd" && line.caret == 1 && line.selection == nil)
        let second = line.deleteForward()
        #expect(second && line.text == "ad" && line.caret == 1)
    }

    @Test func theSelectedTextGoes() {
        for forward in [true, false] {
            var line = LineEditor("abcd")
            line.placeCaret(at: forward ? 1 : 3)
            for _ in 0..<2 { line.move(.character, forward: forward, extending: true) }
            #expect(line.selection == 1..<3)
            let deleted = line.deleteForward()
            #expect(deleted && line.text == "ad" && line.caret == 1 && line.selection == nil)
            let undid = line.undo()
            #expect(undid && line.text == "abcd" && line.selection == 1..<3)
        }
    }

    @Test func atTheEndNothingChanges() {
        for text in ["", "abc"] {
            var line = LineEditor(text)
            let deleted = line.deleteForward()
            #expect(!deleted && line == LineEditor(text) && !line.canUndo)
        }
    }

    @Test(arguments: emoji)
    func anEmojiOfSeveralPartsGoesAsOne(_ emoji: String) {
        var line = LineEditor("A" + emoji + "B")
        line.placeCaret(at: 1)
        let deleted = line.deleteForward()
        #expect(deleted && line.text == "AB" && line.caret == 1)
        let undid = line.undo()
        #expect(undid && Array(line.text.unicodeScalars) == Array(("A" + emoji + "B").unicodeScalars) && line.caret == 1)
        let redid = line.redo()
        #expect(redid && line.text == "AB" && line.caret == 1)
    }

    @Test func aRunOfDeletingIsOneStepAndTypingAfterItAnother() {
        var line = LineEditor("abcd")
        line.placeCaret(at: 1)
        line.deleteForward()
        line.deleteForward()
        line.insert("x", as: .typing)
        #expect(line.text == "axd")
        let undidTyping = line.undo()
        #expect(undidTyping && line.text == "ad" && line.caret == 1)
        let undidDeleting = line.undo()
        #expect(undidDeleting && line.text == "abcd" && line.caret == 1)
    }

    static func open(_ text: String, lefts: Int = 0) throws -> FakeHost {
        let host = try Line.followUp.open(text)
        host.appTypesKeys = true
        for _ in 0..<lefts { host.press(left) }
        return host
    }

    static func expect(_ host: FakeHost, _ text: String, caret: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.composer.refineText == text && host.composer.refineCaret == caret, "\(host.composer.refineText), \(host.composer.refineCaret)", sourceLocation: sourceLocation)
        #expect(host.panel?.input?.text == text && host.document.isEmpty, "\(String(describing: host.panel?.input)), \(host.document)", sourceLocation: sourceLocation)
    }

    @Test func inTheLineUnderAnAnswerTheCharacterAfterTheCaretGoesAndComesBack() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.open("please check", lefts: 5)
            #expect(host.press(Self.forwardDelete))
            Self.expect(host, "please heck", caret: 7)
            #expect(host.press(Self.commandZ))
            Self.expect(host, "please check", caret: 7)
            #expect(host.press(Self.commandShiftZ))
            Self.expect(host, "please heck", caret: 7)
        }
    }

    @Test func inTheLineUnderAnAnswerTheSelectedTextGoesAndComesBack() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.open("please check")
            for _ in 0..<5 { host.press(Self.shiftLeft) }
            #expect(host.composer.refineSelection == 7..<12)
            #expect(host.press(Self.forwardDelete))
            Self.expect(host, "please ", caret: 7)
            #expect(host.press(Self.commandZ) && host.composer.refineSelection == 7..<12)
            #expect(host.composer.refineText == "please check")
        }
    }

    @Test func atTheEndOfTheLineTheKeyStaysHere() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.open("please check")
            #expect(host.press(Self.forwardDelete))
            Self.expect(host, "please check", caret: 12)
            host.press(Self.commandZ)
            #expect(host.composer.refineText != "please check", "nothing to bring back: the typing is undone")
        }
    }

    @Test(arguments: emoji)
    func inTheLineUnderAnAnswerAnEmojiGoesAsOne(_ emoji: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.open("please ")
            host.composer.appendRefine(emoji + "ok")
            for _ in 0..<3 { host.press(Self.left) }
            #expect(host.press(Self.forwardDelete))
            Self.expect(host, "please ok", caret: 7)
            #expect(host.press(Self.commandZ) && host.composer.refineText == "please " + emoji + "ok" && host.composer.refineCaret == 7)
        }
    }

    @Test func pinyinBeingTypedKeepsTheTextAfterTheCaret() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.open("please check", lefts: 5)
            host.type("nihao")
            try #require(host.composer.engineState.isComposing)
            #expect(host.press(Self.forwardDelete))
            #expect(host.composer.refineText == "please check" && host.document.isEmpty, "\(host.composer.refineText)")
        }
    }
}
