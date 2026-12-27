import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AgentTextAnywhereAcceptanceTests {
    typealias Returns = AgentReturnsSessionAcceptanceTests
    typealias Review = Quality079EgressReviewAcceptanceTests

    static let notes = "com.apple.Notes"
    static let questions = [Returns.question, "reply to Ann that 3 works", "translate good morning into French"]
    static let appNames = ["WeChat", "Teams", "Lark", "Chrome", "iMessage", "Discord", "Notes", "Slack"]

    @Test func theParagraphIsTheSameInEveryAppAndForEveryQuestion() throws {
        let paragraph = try Returns.paragraphElsewhere()
        for app in Returns.otherApps {
            for question in Self.questions {
                #expect(try Returns.sent(asking: question, from: app) == question + "\n\n" + paragraph, "\(app)")
            }
        }
        for name in Self.appNames + Returns.otherApps {
            #expect(!paragraph.contains(name), "\(name) is in \(paragraph)")
        }
    }

    @Test(arguments: [nil, FieldPlace(), FieldPlace(window: "Zorquil budget", label: "Message Vexmar")])
    func nothingOfTheFieldGoesOut(place: FieldPlace?) throws {
        let prompt = try Returns.sent(from: Self.notes, in: place)
        #expect(try prompt == Returns.question + "\n\n" + Returns.paragraphElsewhere())
        #expect(!prompt.contains("Zorquil") && !prompt.contains("Vexmar"), "\(prompt)")
    }

    @Test(arguments: [("is ann@example.com right", "is [EMAIL_1] right"), ("is Zorquil plain", "is [ITEM_1] plain"),
                      ("is Markdown fine", "is [ITEM_1] fine")])
    func hiddenValuesAreReplacedInTheQuestionAndTheParagraphStaysAsItIs(typed: String, hidden: String) throws {
        let redaction = RedactionSettings(enabled: true, customWords: ["Zorquil", "Markdown"])
        let prompt = try Returns.sent(asking: typed, from: Self.notes, redaction: redaction)
        #expect(try prompt == hidden + "\n\n" + Returns.paragraphElsewhere())
        #expect(AgentPlace.question(in: prompt) == hidden)
    }

    @Test func thePageGoesInFrontOfTheParagraph() async throws {
        try await withInterfaceLanguage("en") {
            let paragraph = try Returns.paragraphElsewhere()
            let (typed, onPage, word) = (Review.control(), Review.control(), "Zorquil" + ESSentinel.letters(6))
            let page = Review.HeldPage(PageContext(url: "https://example.com/build/7", title: "Build 7",
                                                   visible: "Step 3 failed: \(onPage) \(word) in build 7"), held: false)
            let rig = Review.agentRig(.background, page: page, words: [word])
            Review.submitAgent(rig, "\(typed) fix it")
            let sink = Review.Launch.background.sink
            rig.host.settle { !rig.host.session.waitsForPage && rig.sinks().any(sink, holds: typed) }
            let started = rig.sinks().entries.filter { $0.sink == sink }.map(\.text)
            try #require(started.count == 1, "\(started)")
            let prompt = try #require(started.first)
            try #require(prompt.hasSuffix("\n\n" + paragraph), "the paragraph isn't last: \(prompt)")
            let before = String(prompt.dropLast(paragraph.count + 2))
            #expect(ESScan.holds(before, typed) && ESScan.holds(before, onPage) && before.contains("[ITEM_1]"), "\(before)")
            #expect(!before.contains(paragraph) && !ESScan.holds(prompt, word), "\(prompt)")
            #expect(AgentPlace.question(in: prompt) == before)
        }
    }

    @Test func aKnownSlackChatKeepsItsOwnParagraphAndOnlyThatOne() throws {
        let elsewhere = try Returns.paragraphElsewhere()
        let prompts = try Self.questions.map { try Returns.sent(asking: $0, from: Returns.slack) }
        let behind = zip(Self.questions, prompts).map { question, prompt -> String in
            #expect(prompt.hasPrefix(question + "\n\n") && AgentPlace.question(in: prompt) == question, "\(prompt)")
            return String(prompt.dropFirst(question.count + 2))
        }
        let own = try #require(behind.first)
        #expect(behind.allSatisfy { $0 == own } && own != elsewhere, "\(behind)")
        #expect(own.contains("message") && !own.contains(elsewhere), "\(own)")
    }

    @Test(arguments: [Returns.slack] + Returns.otherApps)
    func anAgentThatOpensInTerminalGetsExactlyWhatWasTyped(app: String) {
        let shell = Returns.Shell(app: app, inBackground: false)
        shell.ask(Returns.question, in: Returns.ann)
        #expect(shell.host.settle { shell.inTerminal == 1 })
        #expect(shell.terminalPrompts == [Returns.question] && shell.asked.prompts.isEmpty)
    }

    @Test(arguments: [Returns.slack, notes])
    func theQuestionComesBackWithoutEitherParagraph(app: String) throws {
        let behind = try String(Returns.sent(from: app).dropFirst(Returns.question.count))
        for question in Self.questions + ["First.\n\nSecond.", "会议几点开始"] {
            #expect(AgentPlace.question(in: question + behind) == question)
            #expect(AgentPlace.question(in: question) == question)
        }
    }
}
