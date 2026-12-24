import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyWithoutPageUnchangedAcceptanceTests {
    typealias Rig = ReplyOwnLastRig

    struct Recorded: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let context: ReplyContext
        let message: String
    }

    static func context(_ intent: String = "say yes", window: String? = nil, screenshot: String? = nil, conversation: Bool = false,
                        ownLast: Bool = false, names: String = "") -> ReplyContext {
        var context = ReplyContext(intent: intent, screenshot: screenshot, window: window)
        (context.windowIsConversation, context.followUp, context.yourName) = (conversation, ownLast, names)
        return context
    }

    static let undated = "The dates of these messages are unknown: no date or time was read with them. "
        + "Don't guess them or assume the messages are from today."
    static let named = "The user is: Alex Example, alexe. Messages signed with any of these names are the user's own; "
        + "write the replies as the user."

    static func ownLast(_ tag: String) -> String {
        "The latest message in <\(tag)> is the user's own: write 3 follow-ups to it, what the user would send next after it, "
            + "not replies to the messages before it. The user wrote it and nobody has answered yet: go on from it as its writer, "
            + "never thank for it, confirm it or answer it."
    }

    static let recorded = [
        Recorded(testDescription: "only an intent", context: context(), message: "<intent>say yes</intent>"),
        Recorded(testDescription: "a selection", context: ReplyContext(selection: "Lunch at noon?"),
                 message: "<selected_text>\nLunch at noon?\n</selected_text>"),
        Recorded(testDescription: "a selection and an intent", context: ReplyContext(intent: "say yes", selection: "a < b & c"),
                 message: "<intent>say yes</intent>\n<selected_text>\na &lt; b &amp; c\n</selected_text>"),
        Recorded(testDescription: "an unlabelled window", context: context(window: "me\nto Ann\nShall we meet?"),
                 message: "<intent>say yes</intent>\n<window>\nme\nto Ann\nShall we meet?\n</window>"),
        Recorded(testDescription: "an unlabelled window and the names",
                 context: context(window: "Alex Example\nto Ann\nShall we meet?", names: "Alex Example, alexe"),
                 message: "<intent>say yes</intent>\n\(named)\n<window>\nAlex Example\nto Ann\nShall we meet?\n</window>"),
        Recorded(testDescription: "an unlabelled conversation", context: context("", window: "Ann: hi\nBo: hello", conversation: true),
                 message: "\(undated)\n<window>\nAnn: hi\nBo: hello\n</window>"),
        Recorded(testDescription: "a labelled chat, the user's own last",
                 context: context(window: "them: lunch?\nme: at noon", conversation: true, ownLast: true, names: "Alex Example, alexe"),
                 message: "<intent>say yes</intent>\n\(named)\n\(ownLast("window"))\n\(undated)\n<window>\nthem: lunch?\nme: at noon\n</window>"),
        Recorded(testDescription: "a labelled chat, theirs last", context: context(window: "me: lunch?\nthem: at noon", conversation: true),
                 message: "<intent>say yes</intent>\n\(undated)\n<window>\nme: lunch?\nthem: at noon\n</window>"),
        Recorded(testDescription: "a screenshot, the user's own last", context: context(screenshot: "them: lunch?\nme: at noon", ownLast: true),
                 message: "<intent>say yes</intent>\n\(ownLast("screenshot"))\n\(undated)\n<screenshot>\nthem: lunch?\nme: at noon\n</screenshot>"),
        Recorded(testDescription: "a screenshot, theirs last", context: context(screenshot: "me: lunch?\nthem: at noon"),
                 message: "<intent>say yes</intent>\n\(undated)\n<screenshot>\nme: lunch?\nthem: at noon\n</screenshot>"),
    ]

    @Test(arguments: recorded)
    func theRequestIsAsBefore(_ recorded: Recorded) {
        #expect(Prompt.replyMessage(recorded.context) == recorded.message)
        for appClass in [AppClass.chat, .mail, .other] {
            let request = Rig.request(recorded.message, appClass)
            #expect(request.messages.map(\.role) == ["user"] && request.messages.flatMap(\.content).map(\.text) == [recorded.message])
            #expect(!Rig.texts(request).contains { $0.contains(Rig.asks) }, "\(appClass)")
            let refined = Rig.request(recorded.message, appClass, turns: Rig.turns(["shorter"]))
            #expect(refined.messages.first?.content.map(\.text) == [recorded.message])
            #expect(!Rig.texts(refined).contains { $0.contains(Rig.asks) }, "\(appClass), refined")
        }
    }
}
