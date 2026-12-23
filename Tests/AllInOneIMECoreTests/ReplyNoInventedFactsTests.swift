import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyNoInventedFactsTests {
    static let forbids = ["don't claim", "do not claim", "never claim", "don't invent", "do not invent", "never invent",
                          "don't make up", "do not make up", "never make up", "don't assert", "do not assert", "never assert",
                          "don't state as fact", "never state as fact"]
    static let scope = ["not in the message", "not in the context", "isn't in the message", "isn't in the context",
                        "not in the tags", "isn't in the tags", "not given", "not stated", "nothing in the", "not shown"]
    static let unknown = ["unknown", "not known", "isn't known", "don't know", "doesn't know", "unsure", "not sure"]

    static var everyPrompt: [(String, String)] {
        AppTone.allCases.flatMap { tone in
            [AppClass.chat, .mail, .other].map { ("\(tone)/\($0)", Prompt.replySystem(tone: tone, appClass: $0).lowercased()) }
        }
    }

    @Test func theInstructionsForbidClaimsNotInTheMessageOrContext() {
        for (name, prompt) in Self.everyPrompt {
            #expect(Self.forbids.contains(where: prompt.contains), "\(name): no rule against invented claims")
            #expect(Self.scope.contains(where: prompt.contains), "\(name): the rule doesn't say 'not in the message/context'")
        }
    }

    @Test func theInstructionsNameActionsAndFactsAsWhatIsNotClaimed() {
        for (name, prompt) in Self.everyPrompt {
            #expect(["action", "done", "checked", "check"].contains(where: prompt.contains), "\(name): actions/checks not named")
            #expect(["booking", "booked", "confirm", "fact"].contains(where: prompt.contains), "\(name): bookings/facts not named")
        }
    }

    @Test func theInstructionsSayWhatToDoWhenSomethingIsUnknown() {
        for (name, prompt) in Self.everyPrompt {
            #expect(Self.unknown.contains(where: prompt.contains), "\(name): nothing on what isn't known")
            #expect(prompt.contains("ask") || prompt.contains("without"), "\(name): no 'ask' or 'without asserting it'")
        }
    }

    @Test func theInstructionsAllowAScreenshotPictureFileOrLinkOnlyIfTheConversationOrTheIntentSpeaksOfIt() {
        for (name, prompt) in Self.everyPrompt {
            let rules = prompt.components(separatedBy: "\n- ")
            #expect(rules.contains { rule in
                ["screenshot", "picture", "file", "link", "only if", "conversation", "intent"].allSatisfy(rule.contains)
            }, "\(name): no rule on what the conversation doesn't speak of")
        }
    }

    @Test func theReplyCacheVersionWasBumped() {
        #expect(Prompt.replyVersion > 4, "replyVersion \(Prompt.replyVersion): bump it with the new rule")
    }
}
