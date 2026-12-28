import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct KoreanAfterTheMagicKeyAcceptanceTests {
    typealias Rig = KoreanAfterTheMagicKeyRig

    static let sentences = [
        ("dusck tlscjd", "연차 신청"), ("rlaeofl wjsghk", "김대리 전화"), ("tkwlsdmf wnj", "사진을 줘"), ("qksrkqtmqslek", "반갑습니다"),
        ("RkfRma", "깔끔"),
    ]

    @Test(arguments: sentences)
    func theAIGetsTheHangul(keys: String, text: String) throws {
        let field = Rig()
        field.type("@" + keys)
        #expect(field.host.preedit.contains(text), "the line shows \(field.host.preedit)")
        let sent = try #require(field.returnSends(), "nothing asked; the draft is \(field.composer.draft)")
        #expect(sent.contains(text) && !sent.contains(keys), "\(sent)")
    }

    @Test func theLineShowsTheHangulAsItIsTyped() {
        let field = Rig()
        field.type("@dusck")
        #expect(field.host.preedit.contains("연차"), "\(field.host.preedit)")
        field.type(" tls")
        #expect(field.host.preedit.contains("연차 신"), "\(field.host.preedit)")
        #expect(field.host.document.isEmpty, "\(field.host.document)")
    }

    @Test func aBackspaceTakesBackOneJamo() throws {
        let field = Rig()
        field.type("@dusck")
        field.host.press(Rig.backspace)
        field.type("n")
        #expect(field.host.preedit.contains("연추"), "\(field.host.preedit)")
        let sent = try #require(field.returnSends())
        #expect(sent.contains("연추"), "\(sent)")
    }

    @Test func escPutsTheHangulInTheText() {
        let field = Rig()
        field.type("@rlaeofl")
        field.host.press(FakeHost.escape)
        #expect(field.host.document == "@김대리" && field.host.panel == nil, "\(field.host.document)")
    }

    @Test func theSameWithACombinationAsTheMagicKey() throws {
        let field = Rig(chord: true)
        field.host.press(KeyEvent(keyCode: VirtualKey.space, characters: " ", modifiers: .command))
        field.type("dusck tlscjd")
        #expect(field.host.preedit.contains("연차 신청"), "\(field.host.preedit)")
        let sent = try #require(field.returnSends())
        #expect(sent.contains("연차 신청"), "\(sent)")
    }

    @Test func theSameWithKoreanAsTheSecondLanguage() throws {
        let field = Rig([.english, .korean])
        field.type("@dusck tlscjd")
        let sent = try #require(field.returnSends())
        #expect(sent.contains("연차 신청"), "\(sent)")
    }

    @Test func anInstructionForTheSelectionIsHangul() throws {
        let selected = "회의 자료 보내", field = Rig(selected: selected)
        field.type("@ej wjdwndgkrp")
        #expect(field.host.preedit.contains("더 정중하게"), "\(field.host.preedit)")
        let sent = try #require(field.returnSends(), "nothing asked; the draft is \(field.composer.draft)")
        #expect(sent.contains("더 정중하게") && sent.contains(selected) && !sent.contains("wjdwndgkrp"), "\(sent)")
        #expect(field.host.document == selected)
    }

    static let asked = ["@question gksrmf", "@improve gksrmf"]

    @Test(arguments: asked)
    func aFollowUpIsHangul(first: String) throws {
        let field = Rig()
        try field.answered(first)
        field.type("ej wjdwnd")
        #expect(field.line == "더 정중", "\(field.line)")
        field.type("gkrp")
        #expect(field.line == "더 정중하게" && field.host.document.isEmpty, "\(field.line)")
        let sent = try #require(field.returnSends(2), "no follow-up asked: \(field.model.requests.count) requests")
        #expect(sent.contains("더 정중하게") && !sent.contains("wjdwndgkrp"), "\(sent)")
        #expect(field.composer.chatRounds.last?.question == "더 정중하게", "\(field.composer.chatRounds)")
    }

    @Test(arguments: asked)
    func backspaceInAFollowUpTakesBackOneJamo(first: String) throws {
        let field = Rig()
        try field.answered(first)
        field.type("gksekfr")
        #expect(field.line == "한닭", "\(field.line)")
        for left in ["한달", "한다", "한ㄷ", "한", ""] {
            field.host.press(Rig.backspace)
            #expect(field.line == left, "\(field.line), not \(left)")
        }
        #expect(field.composer.isQuestionChat && field.host.document.isEmpty, "\(field.host.document)")
    }

    @Test(arguments: asked)
    func shiftInAFollowUpGivesTheTenseConsonants(first: String) throws {
        let field = Rig()
        try field.answered(first)
        field.type("RkfRmagkrp")
        #expect(field.line == "깔끔하게", "\(field.line)")
        let sent = try #require(field.returnSends(2))
        #expect(sent.contains("깔끔하게"), "\(sent)")
    }

    static let names = Command.builtins.map(\.name) + [KoreanAfterTheMagicKeyRig.shout.name]

    @Test(arguments: names)
    func lettersThatNameACommandHaveTheSameRows(name: String) {
        for count in 1...name.count {
            let letters = String(name.prefix(count)).lowercased(), korean = Rig(), english = Rig(typing: .english)
            korean.type("@" + letters)
            english.type("@" + letters)
            #expect(korean.composer.inputLanguage == .korean && english.composer.inputLanguage == .english)
            #expect(!korean.rows.isEmpty && korean.rows == english.rows, "@\(letters): \(korean.rows), in English \(english.rows)")
            #expect(korean.composer.oneAtHighlighted == 0)
        }
    }

    @Test(arguments: ["tr", "improve", "note"])
    func lettersThatNameACommandHaveTheSameRowsOnASelection(letters: String) {
        let korean = Rig(selected: "회의 자료 보내"), english = Rig(typing: .english, selected: "회의 자료 보내")
        korean.type("@" + letters)
        english.type("@" + letters)
        #expect(korean.rows == english.rows && korean.rows.first?.hasPrefix("command:" + letters) == true, "\(korean.rows), in English \(english.rows)")
    }

    @Test func aCommandsNameIsTypedInLetters() throws {
        let improve = Rig()
        improve.type("@improve ")
        #expect(improve.composer.draft == "@improve ")
        improve.type("dkssud")
        let sent = try #require(improve.returnSends())
        #expect(sent.contains("안녕"), "\(sent)")

        let translate = Rig()
        translate.type("@tr")
        translate.host.press(FakeHost.tab)
        #expect(translate.composer.draft == "@translate ")

        let reminder = Rig()
        reminder.type("@rem")
        reminder.host.press(FakeHost.enter)
        #expect(reminder.composer.draft == "@reminder ")
    }

    @Test func whatACommandTakesInLettersStaysInLetters() {
        let open = Rig()
        open.type("@open safari")
        #expect(open.composer.draft == "@open safari" && open.host.preedit.contains("safari"), "\(open.host.preedit)")

        let shout = Rig()
        shout.type("@shout hello")
        #expect(shout.composer.draft == "@shout hello")
        shout.host.press(FakeHost.enter)
        #expect(shout.host.settle { !shout.programs.withLock { $0 }.isEmpty })
        #expect(shout.programs.withLock { $0 } == ["hello"])
    }

    @Test func aSumIsWorkedOut() {
        let field = Rig()
        field.type("@3*7+2")
        #expect(field.rows.first == "value:23", "\(field.rows)")
        field.host.press(FakeHost.enter)
        #expect(field.host.document == "23", "\(field.host.document)")
    }

    static let otherLanguages: [(Language, String, String)] = [
        (.english, "dusck tlscjd", "dusck tlscjd"), (.chinese, "nichifanlema ", "你吃饭了吗"), (.french, "bonjour bob", "bonjour bob"),
        (.hindi, "namaste ", "नमस्ते"),
    ]

    @Test(arguments: otherLanguages)
    func otherInputLanguagesTypeAsBefore(input: Language, keys: String, text: String) throws {
        let field = Rig([.english, .chinese, .french, .korean, .hindi], typing: input)
        #expect(field.composer.inputLanguage == input)
        field.type("@" + keys)
        let sent = try #require(field.returnSends(), "nothing asked; the draft is \(field.composer.draft)")
        #expect(sent.contains(text), "\(sent)")
    }

    static let otherFollowUps: [(Language, String, String)] = [
        (.english, "shorter gks", "shorter gks"), (.chinese, "nihao ", "你好"), (.french, "plus court", "plus court"),
    ]

    @Test(arguments: otherFollowUps)
    func otherInputLanguagesTypeFollowUpsAsBefore(input: Language, keys: String, text: String) throws {
        let field = Rig([.english, .chinese, .french, .korean], typing: input)
        try field.answered("@question " + (input == .chinese ? "nihao " : "hello"))
        field.type(keys)
        #expect(field.line == text, "\(field.line)")
        let sent = try #require(field.returnSends(2))
        #expect(sent.contains(text), "\(sent)")
    }

    @Test func aTapOfShiftGivesLettersInAFollowUp() throws {
        let field = Rig()
        try field.answered("@question gksrmf")
        field.tapShift()
        try #require(field.composer.inputLanguage == .english)
        field.type("shorter")
        #expect(field.line == "shorter", "\(field.line)")
    }
}
