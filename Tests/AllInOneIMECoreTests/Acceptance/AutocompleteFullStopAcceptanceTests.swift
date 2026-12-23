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

    @Test(arguments: whole + addresses)
    func onTheDeviceItComesWholeToo(_ said: Said) async throws {
        #expect(try await Form.offeredOnDevice(said.answer, before: said.before) == said.answer)
    }

    @Test(arguments: [Said("那我们就约在", "明天下午三点见。"), Said("这个时间你", "可以吗？"), Said("收到你的消息，", "太好了！")])
    func aWideSentenceEndEndsTheReadingAtOnce(_ said: Said) async throws {
        #expect(Autocomplete.isEnough(said.answer))
        #expect(try await Form.offered([Form.opening, said.answer], before: said.before, stop: "refusal") == said.answer)
    }

    @Test(arguments: [" on Friday.", " next Wednesday?", " on Friday!"])
    func aSentenceEndWaitsForOnePieceMoreNotForTheNextSentence(_ sentence: String) async throws {
        #expect(!Autocomplete.isEnough(sentence) && Autocomplete.isEnough(sentence + " I"))
        #expect(try await Form.offered([Form.opening, sentence, " I can"], stop: "refusal") == sentence)
    }

    @Test func aQuestionAndAnExclamationMarkInARowStayTogether() async throws {
        let before = "He is not coming,", said = " really?!"
        #expect(!Autocomplete.isEnough(said) && Autocomplete.isEnough(said + " "))
        #expect(try await Form.offered([Form.opening, " really", "?", "!", " "], before: before, stop: "refusal") == said)
        for answer in [said + " Yes", Form.marked(said + " Yes")] { try await Form.expect(answer, said, before: before) }
    }
}
