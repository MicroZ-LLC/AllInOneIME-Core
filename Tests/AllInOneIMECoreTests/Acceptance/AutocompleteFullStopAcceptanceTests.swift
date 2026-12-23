import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AutocompleteFullStopAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static let whole = [
        Said("It takes about", " 3.5 hours."), Said("That comes to", " $12.50 per person."), Said("Have a look at", " example.com for details."),
        Said("The steps are in the", " README.md file."), Said("We released", " version 0.7.9 on Monday."),
        Said("The guide is at", " https://www.example.org/guide.html for now."),
    ]
    static let addresses = [Said("Please open", " https://example.com/list?q=1 for it."), Said("You can read", " https://example.com/a!b now.")]

    static let pauses = [
        Said("说实话", "我觉得……还是算了吧。"), Said("The answer could be", " yes…or no."), Said("Let's meet tomorrow (", "around 3 p.m.)."),
        Said("They told us (“we will", " be late.”)."),
    ]
    static let names = [
        Said("I will talk about it", " with M. Dupont tomorrow."), Said("The book is by", " J. R. Smith and others."),
        Said("Please send it to", " the U.S. office first."), Said("We meet at", " St. Pancras station."), Said("It costs", " approx. 40 euros."),
        Said("I work for", " Acme Inc. in Boston."), Said("The offer is from", " Acme Ltd. and Sons."), Said("It is in", " room Nr. 5 upstairs."),
    ]
    static let months = ["Jan", "Feb", "Mar", "Apr", "Jun", "Jul", "Aug", "Sep", "Sept", "Oct", "Nov", "Dec"].map {
        Said("The review is on", " \($0). 5 at noon.")
    }

    static let hours = [
        Said("Dinner is at", " 6 p.m. tomorrow, so could you pick me up?"), Said("We meet on", " Monday at 10 a.m. in the main room."),
        Said("The call is", " at 3 p.m. EST on Friday."),
    ]
    static let numbered = [
        Said("Look at", " No. 5 on the list."), Said("Have a look at", " Fig. 2 and p. 12."), Said("It is on", " pp. 12 to 14 in vol. 2."),
        Said("These are", " nos. 3 and 4."), Said("It costs", " ca. 40 euros."),
    ]
    static let dates = [
        Said("Wir treffen uns", " am 5. Mai um 10 Uhr."), Said("Das Fest ist", " am 12. und 13. Juni in Berlin."), Said("Es beginnt", " am 3. März."),
    ]
    static let letterPairs = [Said("Wir treffen uns", " z. B. am Montag."), Said("Das ist", " d. h. erst morgen.")]
    static let otherLanguages = [
        Said("Das dauert", " i. d. R. zwei Tage."), Said("Prends un fruit,", " p. ex. une pomme."), Said("Nimm den Bus", " bzw. die Bahn."),
        Said("Hablé con la", " Sra. López ayer."),
    ]
    static let all = [whole, addresses, pauses, names, months, hours, numbered, dates, letterPairs, otherLanguages].flatMap { $0 }

    static func tokens(of text: String) -> [String] {
        text.reduce(into: [String]()) { tokens, character in
            let last = tokens.last?.last
            let inAWord = character.isLetter && (last?.isLetter == true || last == " ")
            if inAWord || character.isNumber && last?.isNumber == true {
                tokens[tokens.count - 1].append(character)
            } else {
                tokens.append(String(character))
            }
        }
    }

    static func expectWhole(_ said: Said, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for end in said.answer.indices.dropLast() {
            let read = String(said.answer[...end])
            #expect(!Autocomplete.isEnough(read), "\(read.debugDescription)", sourceLocation: sourceLocation)
        }
        for answer in [said.answer, Form.marked(said.answer)] {
            try await Form.expect(answer, said.answer, before: said.before, sourceLocation: sourceLocation)
            let read = try await Form.offered(tokens(of: answer), before: said.before)
            #expect(read == said.answer, "\(answer.debugDescription) token by token", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: whole)
    func theFullStopOfANumberOrANameDoesNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
    }

    @Test(arguments: addresses)
    func aQuestionOrExclamationMarkInAWebAddressDoesNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
    }

    @Test(arguments: pauses)
    func dotsAQuoteOrABracketAtTheEndSoFarDoNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
    }

    @Test(arguments: names + months)
    func aShortenedNameWordOrMonthDoesNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
    }

    @Test(arguments: hours + numbered)
    func anHourOrAWordInFrontOfANumberDoesNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
    }

    @Test(arguments: dates + letterPairs)
    func aGermanDateOrAPairOfLettersDoesNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
    }

    @Test(arguments: otherLanguages)
    func aShortenedWordOfAnotherLanguageDoesNotEndTheReading(_ said: Said) async throws {
        try await Self.expectWhole(said)
        try await Form.expectWhereverAPieceEnds(said.answer, said.answer, before: said.before)
    }

    static let twoSentences = [
        (Said("They know more", " than I."), " We should ask."), (Said("Let us meet", " at 3 p.m."), " We can start then."),
        (Said("Dinner is at", " 3 p.m."), " See you there."), (Said("Let us meet", " at 3 p.m."), " I will be there."),
        (Said("I asked and they said", " No."), " That is fine."), (Said("We meet", " at 5."), " See you there."),
        (Said("We meet", " at 5."), " May I come too?"), (Said("Не волнуйся,", " это сделал я."), " Завтра расскажу."),
        (Said("This is", " the value of x."), " Then we go on."),
    ]

    @Test(arguments: twoSentences)
    func aShortWordOrANumberAtTheEndOfASentenceStillEndsIt(_ said: Said, _ next: String) async throws {
        try await Form.expectOnDeviceToo(said.answer + next, said.answer, before: said.before)
    }

    @Test(arguments: all)
    func onTheDeviceItComesWholeToo(_ said: Said) async throws {
        #expect(try await Form.offeredOnDevice(said.answer, before: said.before) == said.answer)
    }

    @Test(arguments: [Said("那我们就约在", "明天下午三点见。"), Said("这个时间你", "可以吗？"), Said("收到你的消息，", "太好了！"), pauses[0]])
    func aWideSentenceEndEndsTheReadingAtOnce(_ said: Said) async throws {
        #expect(Autocomplete.isEnough(said.answer))
        #expect(try await Form.offered([Form.opening, said.answer], before: said.before, stop: "refusal") == said.answer)
    }

    @Test(arguments: [" on Friday.", " next Wednesday?", " on Friday!", " next Wednesday…"])
    func aSentenceEndWaitsForOnePieceMoreNotForTheNextSentence(_ sentence: String) async throws {
        #expect(!Autocomplete.isEnough(sentence) && Autocomplete.isEnough(sentence + " I"))
        #expect(try await Form.offered([Form.opening, sentence, " I can"], stop: "refusal") == sentence)
    }

    @Test(arguments: [Said("Let's meet tomorrow (", "around noon.)"), Said("They told us “we will", " be late.”")])
    func aClosingQuoteOrBracketWaitsForOnePieceMoreOnly(_ said: Said) async throws {
        #expect(!Autocomplete.isEnough(said.answer) && Autocomplete.isEnough(said.answer + " I"))
        #expect(try await Form.offered([Form.opening, said.answer, " I can"], before: said.before, stop: "refusal") == said.answer)
    }

    @Test func aQuestionAndAnExclamationMarkInARowStayTogether() async throws {
        let before = "He is not coming,", said = " really?!"
        #expect(!Autocomplete.isEnough(said) && Autocomplete.isEnough(said + " "))
        #expect(try await Form.offered([Form.opening, " really", "?", "!", " "], before: before, stop: "refusal") == said)
        for answer in [said + " Yes", Form.marked(said + " Yes")] { try await Form.expect(answer, said, before: before) }
    }
}
