import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteQuotesAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static let several = [
        Said("You can answer with", " \"yes\" or \"no\""), Said("You can answer with", " “yes” or “no”"),
        Said("You can answer with", " 'yes' or 'no'"), Said("请回答", "「是」或「否」"), Said("First run", " `git add` and `git commit`"),
    ]

    @Test(arguments: several)
    func quotesAroundTwoWordsStay(_ said: Said) async throws {
        try await Form.expectWithTheMarksAndWithout(said.answer, said.answer, before: said.before)
    }

    static let around = [
        (Said(Form.before, " \"next Wednesday\""), " next Wednesday"), (Said(Form.before, " “next Wednesday”"), " next Wednesday"),
        (Said("我们能把截止日期推到", "「下周三」"), "下周三"), (Said("Then run", " `git commit`"), " git commit"),
        (Said("I told them", " 'don't forget the keys'"), " don't forget the keys"),
        (Said("I told them", " 'don't say it's done'"), " don't say it's done"),
    ]

    @Test(arguments: around)
    func quotesAroundTheWholeAnswerAreTakenOff(_ said: Said, _ words: String) async throws {
        try await Form.expectWithTheMarksAndWithout(said.answer, words, before: said.before)
    }

    @Test func inAFieldTheQuotesGoInAsTheyShow() async {
        await withInterfaceLanguage("en") {
            let (said, whole) = (Self.several[0], Self.around[0])
            for answer in [said.answer, Form.marked(said.answer)] { Form.expectInAField(answer, said.answer, before: said.before) }
            Form.expectInAField(Form.marked(whole.0.answer), whole.1)
        }
    }

    @Test(arguments: ["a<b", "a<c", "x<a", "a</b"])
    func aLessThanSignAtTheVeryEndInsideTheMarksStays(_ end: String) async throws {
        let words = " check that " + end
        try await Form.expect(Form.marked(words), words, before: "First we")
    }

    @Test(arguments: ["<a", "<aft", "</af", "<bef", "</be", "<car"])
    func aMarkCutInTheMiddleIsStillTakenOff(_ piece: String) async throws {
        for answer in [Form.words, Form.opening + Form.words] { try await Form.expect(answer + piece, Form.words) }
    }
}
