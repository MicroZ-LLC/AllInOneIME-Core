import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteListAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static func expect(_ said: Said, _ shown: String?, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await Form.expectWithTheMarksAndWithout(said.answer, shown, before: said.before, sourceLocation: sourceLocation)
        for answer in [said.answer, Form.marked(said.answer)] {
            let read = try await Form.offered(AutocompleteFullStopAcceptanceTests.tokens(of: answer), before: said.before)
            #expect(read == shown, "\(answer.debugDescription) token by token", sourceLocation: sourceLocation)
        }
    }

    static let nextItems = [
        Said("1. Buy milk", "\n2. Buy bread"), Said("1) Buy milk", "\n2) Buy bread"), Said("9. Call Anna", "\n10. Write to Bob."),
        Said("1、买牛奶", "\n2、买面包"), Said("1. 买牛奶", "\n2. 买面包"), Said("a. The first thing", "\nb. The second thing"),
        Said("a) The first thing", "\nb) The second thing"), Said("- Buy milk", "\n- Buy bread"), Said("* Buy milk", "\n* Buy bread"),
        Said("• Buy milk", "\n• Buy bread"), Said("· 买牛奶", "\n· 买面包"), Said("Shopping list:", "\n\n- Milk"),
        Said("Do this first:", "\n  1. Call Anna."), Said("1. Buy milk", "\n2."), Said("1. Buy milk", "```text\n2. Buy bread\n```"),
    ]

    @Test(arguments: nextItems)
    func theNextItemOfAListIsNotOfferedBehindThisOne(_ said: Said) async throws { try await Self.expect(said, nil) }

    @Test(arguments: ["1. Buy milk", "Shopping list:\n1. Buy milk"])
    func aRepeatedListWithItsNextItemOffersNothing(_ list: String) async throws {
        let answer = list + "\n2. Buy bread"
        try await Self.expect(Said(list, answer), nil)
        try await Form.expectWhereverAPieceEnds(answer, nil, before: list)
    }

    @Test(arguments: [nextItems[0], nextItems[2], nextItems[3], nextItems[7]])
    func whereverAPieceEndsTheNextItemIsNotOffered(_ said: Said) async throws {
        try await Form.expectWhereverAPieceEnds(said.answer, nil, before: said.before)
    }

    static let goingOn = [
        (Said("1. Buy milk", " and two eggs."), " and two eggs."), (Said("1. Buy milk", " and bread\n2. Call Bob"), " and bread"),
        (Said("- Buy milk", "\n and two eggs."), " and two eggs."), (Said("1. Buy milk\n2.", " Buy bread"), " Buy bread"),
        (Said(Form.before, "\n next Wednesday?"), " next Wednesday?"), (Said("Hi Anna,", "\n\nThanks for your mail."), " Thanks for your mail."),
        (Said("I like it ", "- it is small and fast."), "- it is small and fast."),
    ]

    @Test(arguments: goingOn)
    func whatGoesOnInTheItemOrTheTextIsOffered(_ said: Said, _ shown: String) async throws { try await Self.expect(said, shown) }

    static let numbers = [
        (Said("We need more chairs:", "\n5 people are coming."), " 5 people are coming."), (Said("It takes about", "\n3.5 hours."), " 3.5 hours."),
        (Said("It is ", "\n-5 degrees outside."), "-5 degrees outside."),
    ]

    @Test(arguments: numbers)
    func aNumberAtTheBeginningOfALineIsNoListMark(_ said: Said, _ shown: String) async throws { try await Self.expect(said, shown) }

    @Test(arguments: [nextItems[0], nextItems[7]])
    func inAFieldTheNextItemIsAsAnEmptyAnswer(_ said: Said) async {
        await withInterfaceLanguage("en") {
            let walk = AutocompleteFormWalk(answer: Form.marked(said.answer), before: said.before, next: "s")
            #expect(walk == AutocompleteFormWalk(answer: "", before: said.before, next: "s"), "\(walk)")
        }
    }
}
