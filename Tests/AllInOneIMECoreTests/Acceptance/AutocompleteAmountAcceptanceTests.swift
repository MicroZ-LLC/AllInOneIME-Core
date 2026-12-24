import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteAmountAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static let behindAWord = [
        Said("My flight lands at", "6 p.m."), Said("The total comes to", "$42.50"), Said("It costs about", "€40 a night."),
        Said("It's", "5 p.m. now."),
    ]
    static let behindASign = [
        Said("We agreed on the price.", "$42.50 is fine."), Said("It was cheap,", "$5 each."), Said("How much was it?", "$5, I think."),
        Said("Great!", "$5 is fine."),
    ]

    @Test(arguments: behindAWord + behindASign)
    func aNumberOrAnAmountGetsItsSpace(_ said: Said) async throws {
        for space in ["", " "] { try await Form.expectWithTheMarksAndWithout(space + said.answer, " " + said.answer, before: said.before) }
    }

    @Test(arguments: [Said("Please print it on a", "4 paper."), Said("This is v", "2.0 of the plan.")])
    func behindOneLetterANumberGoesRightOn(_ said: Said) async throws {
        try await Form.expectWithTheMarksAndWithout(said.answer, said.answer, before: said.before)
    }

    @Test func inAFieldTheSpaceGoesInToo() async {
        await withInterfaceLanguage("en") {
            for said in [Self.behindAWord[0], Self.behindAWord[1]] {
                for answer in [said.answer, Form.marked(said.answer)] { Form.expectInAField(answer, " " + said.answer, before: said.before) }
            }
        }
    }
}
