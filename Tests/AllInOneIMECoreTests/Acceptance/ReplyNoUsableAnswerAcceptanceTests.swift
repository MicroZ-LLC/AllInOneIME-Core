import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyNoUsableAnswerAcceptanceTests {
    typealias Tags = TagOnlyAnswerAcceptanceTests

    struct Unusable: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var answer: String

        static let all = [
            Unusable(testDescription: "words without marks", answer: "I need more context to write a reply. What did they say?"),
            Unusable(testDescription: "marked replies that name context tags",
                     answer: ReplyMarksAcceptanceTests.marked(["I need more context: <their_message> is missing.",
                                                               "What does <page> say? I need more context.",
                                                               "Your <intent> is there, but I need more context."])),
        ]
    }

    static func modelWords(in text: String) -> Bool { text.contains("more context") || text.contains("their_message") }

    @Test(arguments: Tags.Backend.allCases, Unusable.all)
    func twiceNoUsableReplyShowsTheAppsWordsAndNoRow(_ backend: Tags.Backend, _ unusable: Unusable) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Tags.Rig(backend)
            rig.script(unusable.answer, unusable.answer)
            rig.pick("reply")
            rig.host.type("got it, thank you")
            rig.host.press(FakeHost.enter)
            rig.settle(2) { rig.requests > 0 }
            if rig.requests == 0 { rig.host.press(FakeHost.enter) }
            try #require(rig.settle { rig.requests > 0 }, "the premise: nothing was sent: \(rig.panelText)")
            let failed = rig.settle(5) { !rig.answering && rig.failureShown }
            #expect(failed, "no message of the app's: \(rig.panelText)")
            #expect(rig.requests == 2, "\(rig.requests) requests")
            let rows = rig.host.composer.choices.filter { $0.kind == .answer }
            #expect(rows.isEmpty, "\(rows)")
            let shown = rig.panelsShown.filter(Self.modelWords)
            #expect(shown.isEmpty, "the model's text was shown: \(shown.prefix(2))")
            if case let .error(message)? = rig.host.panel?.status { #expect(!message.isEmpty && !Self.modelWords(in: message)) }
        }
    }
}
