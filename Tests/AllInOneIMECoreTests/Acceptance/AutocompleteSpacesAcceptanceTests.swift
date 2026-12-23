import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteSpacesAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static let twoWords = [
        Said("Send it to", "me."), Said("I want to", "come over."), Said("I want to", "be there early."), Said("It is too hard for", "me."),
        Said("I'll be", "late."), Said("Let me check with", "her first."), Said("We won three times in a", "row."), Said("Give it to", "us."),
        Said("You can come", "in now."), Said("We can go", "on Friday."), Said("Please tell", "her tomorrow."), Said("I saw", "him today."),
        Said("We need to look", "at it again."), Said("I will be there at", "ten."), Said("I'm not", "able to come."),
        Said("It is all good so", "far."), Said("Take an umbrella in", "case it rains."), Said("It is too far", "away."),
        Said("Can you turn", "around?"),
    ]

    @Test(arguments: twoWords)
    func twoWholeWordsGetASpaceBetweenThem(_ said: Said) async throws {
        for space in ["", " "] { try await Form.expectHoweverItComes(space + said.answer, " " + said.answer, before: said.before) }
    }

    static let oneWord = [
        Said("This is some", "one I know."), Said("I was in", "side the house."), Said("She went in", "to the room."),
        Said("I left with", "out my keys."), Said("I can", "not come."), Said("See you to", "day at noon."), Said("See you to", "morrow at nine."),
        Said("I stayed at home be", "cause of the rain."), Said("I do this very of", "ten."), Said("Give me an", "other one."),
        Said("The docu", "ment is ready."), Said("Is any", "one there?"), Said("Please for", "give me."), Said("It was no", "where to be seen."),
        Said("Do they be", "long to you?"), Said("I did not over", "look it."),
    ]

    @Test(arguments: oneWord)
    func theRestOfAWordGoesRightBehindItsBeginning(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, said.answer, before: said.before)
    }

    static let contractions = [
        Said("I don't", "think we should wait."), Said("I don’t", "think we should wait."), Said("Let's", "see."), Said("Let’s", "start."),
        Said("It's", "so cold today."), Said("It’s", "so cold today."), Said("It's", "not ready."), Said("I'd", "do it."),
        Said("I'm", "at the station."), Said("I’m", "more than happy."), Said("Please don't", "tell her."), Said("She can't", "talk now."),
        Said("We'll", "let you know."), Said("They're", "early."), Said("I've", "even paid."),
    ]

    @Test(arguments: contractions)
    func behindAContractionTheAnswerIsWholeAndHasItsSpace(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, " " + said.answer, before: said.before)
    }

    static let behindMoreWords = [
        Said("We paid", "$50 for the tickets."), Said("We paid", "$50k."), Said("We paid", "for the tickets."), Said("It has", "16GB of RAM."),
        Said("It has", "been raining all day."), Said("We met on Nov", "5 in Berlin."), Said("They held", "3 meetings."),
        Said("They held", "the door open."), Said("Only women", "5 to 8 are here."), Said("The women", "are waiting outside."),
        Said("We had internet", "24 hours a day."), Said("The internet", "is down again."), Said("Of each box", "4 are open."),
        Said("The box", "weighs ten kilos."),
    ]
    static let atTheEnd = [
        Said("We meet at", "6pm."), Said("Lunch is at", "10:30am."), Said("It weighs", "5kg."), Said("It is about", "10km."),
        Said("My birthday is on the", "3rd."), Said("They were born in the", "80s."), Said("The number is", "12345"),
        Said("The total comes to", "$42.50"),
    ]

    @Test(arguments: behindMoreWords + atTheEnd)
    func aNumberAnAmountOrAWordGetsItsSpaceBehindAWord(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, " " + said.answer, before: said.before)
    }

    static let inOnePiece = [
        Said("Look at https://example.com/docs/page", "2.html is the one."), Said("Send it to anna.smith", "88@example.com."),
        Said("It is a base", "64 string."), Said("Please open the file report", "2.pdf first."),
        Said("Open http://localhost:", "8080 in your browser."), Said("Open https://example.com/list?", "q=1 to see it."),
        Said("Look at example.", "com for it."), Said("He said \"", "yes."), Said("He said “", "yes."),
    ]

    @Test(arguments: inOnePiece)
    func noSpaceGoesIntoAnAddressAFileNameOrBehindAnOpeningQuote(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, said.answer, before: said.before)
    }

    static let behindASign = [
        Said("Bring this:", "milk and eggs."), Said("Are you there?", "Yes, I am."), Said("My flight lands at 6 p.m.", "tomorrow."),
        Said("We meet at 10 a.m.", "in the lobby."), Said("He lives in the U.S.", "now."), Said("Sales grew by 25%", "last year."),
        Said("Read the notes (3 pages)", "before the call."), Said("He said \"yes\"", "and left."), Said("He said “yes”", "and left."),
        Said("Mail it to [EMAIL_1]", "before Friday."),
    ]

    @Test(arguments: behindASign)
    func behindASignAWordGetsItsSpace(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, " " + said.answer, before: said.before)
    }

    static let names = [
        Said("I was in LA", "last week."), Said("We start with Plan B", "but only if it rains."), Said("I prefer option B", "because it is cheaper."),
        Said("She works for NASA", "in Houston."), Said("Take vitamin C", "every day."),
    ]

    @Test(arguments: names)
    func aNameInCapitalsOrOneCapitalLetterIsAWholeWord(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, " " + said.answer, before: said.before)
    }

    @Test(arguments: [(Said("The docu", "document is here."), "ment is here."), (Said("Please sched", "schedule a call."), "ule a call.")])
    func aBegunWordIsStillFinished(_ said: Said, _ rest: String) async throws {
        try await Form.expectHoweverItComes(said.answer, rest, before: said.before)
    }

    static let address = Said("Mail it to anna@x.com", "before Friday.")

    @Test func behindAHiddenAddressTheSpaceStandsInFrontOfTheAnswer() async throws {
        var config = Config.default
        config.provider = .apple
        config.redaction = RedactionSettings(enabled: true)
        let own = config, model = StubAppleModel(answer: ["before", "before Friday."])
        let converter = Converter(loadConfig: { own }, appleModel: model)
        let shown = try await converter.autocomplete(Autocomplete.Context(before: Self.address.before), app: nil)
        #expect(shown.text == " before Friday.")
        let prompt = try #require(model.requests.first?.prompt)
        #expect(prompt.contains("Mail it to [EMAIL_1]") && !prompt.contains("anna@x.com"))
    }

    @Test(arguments: [address, twoWords[0], contractions[1], behindASign[2], atTheEnd[0]])
    func inAFieldTheSpaceGoesInToo(_ said: Said) async {
        await withInterfaceLanguage("en") { Form.expectInAField(Form.marked(said.answer), " " + said.answer, before: said.before) }
    }
}
