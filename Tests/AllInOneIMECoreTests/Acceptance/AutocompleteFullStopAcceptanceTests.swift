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

    @Test(arguments: whole)
    func theFullStopOfANumberOrANameDoesNotEndTheReading(_ said: Said) async throws {
        for end in said.answer.indices.dropLast() {
            let read = String(said.answer[...end])
            #expect(!Autocomplete.isEnough(read), "\(read.debugDescription)")
        }
        for answer in [said.answer, Form.marked(said.answer)] {
            try await Form.expect(answer, said.answer, before: said.before)
            let read = try await Form.offered(Self.tokens(of: answer), before: said.before)
            #expect(read == said.answer, "\(answer.debugDescription) token by token")
        }
    }

    @Test(arguments: whole)
    func onTheDeviceItComesWholeToo(_ said: Said) async throws {
        #expect(try await Form.offeredOnDevice(said.answer, before: said.before) == said.answer)
    }

    @Test(arguments: [Said("那我们就约在", "明天下午三点见。"), Said("这个时间你", "可以吗？"), Said("收到你的消息，", "太好了！")])
    func aWideSentenceEndEndsTheReadingAtOnce(_ said: Said) async throws {
        #expect(Autocomplete.isEnough(said.answer))
        #expect(try await Form.offered([Form.opening, said.answer], before: said.before, stop: "refusal") == said.answer)
    }

    @Test func theNextSentenceIsNotWaitedFor() async throws {
        #expect(Autocomplete.isEnough(" on Friday. I"))
        #expect(try await Form.offered([Form.opening, " on Friday.", " I can"], stop: "refusal") == " on Friday.")
    }
}
