import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct PhonesAndCardsBesideDatesAcceptanceTests {
    typealias Cards = CardUnderADateAcceptanceTests

    struct Sent: Sendable, CustomTestStringConvertible {
        let text: String
        let sent: String
        let values: [String]

        var testDescription: String { text.debugDescription }
    }

    static func phone(_ number: String, after before: String = "", then after: String = "") -> Sent {
        Sent(text: before + number + after, sent: before + "[PHONE_1]" + after, values: [number])
    }

    static func card(_ number: String, after before: String = "", then after: String = "") -> Sent {
        Sent(text: before + number + after, sent: before + "[CARD_1]" + after, values: [number])
    }

    static let aboveALine = ["\n2026-12-22", "\n14:32", "\n12月22日", "\n3 people"].map { phone("+86 138 0013 8000", then: $0) }
    static let underAClock = [phone("010 6552 9988", after: "14:32\n"), phone("010 6552 9988", after: "Ann: hello\n14:32\n", then: "\nBob: ok")]
    static let cutByALineBreak = ["+86 138 0013\n8000", "+7 912\n345-67-89", "+1 415\n555-0132"].flatMap {
        [phone($0), phone($0, after: "call "), phone($0, after: "call ", then: "\nBob: ok")]
    }
    static let besideAMark = [
        card("4111111111111111", after: "No."), card("4111111111111111", after: "no."), card("4111 1111 1111 1111", after: "card No."),
        card("4111 1111 1111 1111", after: "Visa-"), card("4111111111111111", after: "Visa-"), card("3782 822463 10005", after: "Amex-"),
        card("4111 1111 1111 1111", then: "-12/28"), card("4111111111111111", then: "-12/28"), card("4111 1111 1111 1111", then: "- thanks"),
    ]
    static let twoCards = ["\n", "\r\n"].flatMap { lineBreak in
        [("4111 1111 1111 1111", "5555 5555 5555 4444"), ("4111111111111111", "5555555555554444"), ("3782 822463 10005", "4111 1111 1111 1111")]
            .map { Sent(text: $0.0 + lineBreak + $0.1, sent: "[CARD_1]" + lineBreak + "[CARD_2]", values: [$0.0, $0.1]) }
    }

    static func expect(_ wanted: Sent, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let (sent, redaction) = try Cards.hidden(PromptText(wanted.text))
        #expect(sent == wanted.sent, "\(wanted.text.debugDescription)", sourceLocation: sourceLocation)
        #expect(redaction.hidden.map(\.value) == wanted.values, "\(redaction.hidden)", sourceLocation: sourceLocation)
        #expect(redaction.restore(sent) == wanted.text, sourceLocation: sourceLocation)
    }

    @Test(arguments: aboveALine)
    func anInternationalNumberAboveALineThatBeginsWithDigitsIsHiddenWhole(_ wanted: Sent) throws { try Self.expect(wanted) }

    @Test(arguments: underAClock)
    func aLandlineUnderAClockIsHiddenAndTheClockStays(_ wanted: Sent) throws { try Self.expect(wanted) }

    @Test(arguments: cutByALineBreak)
    func aNumberThatALineBreakCutsIsHiddenWhole(_ wanted: Sent) throws { try Self.expect(wanted) }

    @Test(arguments: besideAMark)
    func aCardBesideNoOrAHyphenIsHidden(_ wanted: Sent) throws { try Self.expect(wanted) }

    @Test(arguments: twoCards)
    func twoCardsOnTwoLinesAreTwoValues(_ wanted: Sent) throws { try Self.expect(wanted) }

    @Test(arguments: [
        "1.4111111111111111", "41111111111111111111", "1,411,111,111,111,111", "4,111,111,111,111,111",
        "version 4.1111.1111.11111111", "192.168.111.111", "tracking 4111 1111 1111 1112", "4111111111111112",
    ])
    func whatIsNoCardIsNoCard(_ text: String) throws {
        let (sent, redaction) = try Cards.hidden(PromptText(text))
        #expect(!sent.contains("[CARD") && !redaction.hidden.contains { $0.kind == .card }, "\(sent)")
    }

    @Test(arguments: ["4111 ", "4 1 1 ", "4111 1111 1111 1111 ", "+86 138 0013 8000 ", "010 6552 9988 ", "4111\n", "1234 5678\n"])
    func ninetyThousandDigitsTakeAtMostSixAndAHalfTimesAsLongAsThirtyThousand(_ part: String) throws {
        func text(_ digits: Int) -> String { String(repeating: part, count: digits / part.filter(\.isNumber).count) }
        func time(_ text: String) throws -> Duration {
            var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
            return Timing.cpuTime { _ = redaction.hide(PromptText(text)) }
        }
        let (short, long) = (text(30_000), text(90_000))
        var rounds: [(third: Duration, whole: Duration)] = [], isFast = false
        while !isFast, rounds.count < 5 {
            rounds.append((try time(short), try time(long)))
            let third = rounds.map(\.third).min() ?? .zero, whole = rounds.map(\.whole).min() ?? .zero
            isFast = whole * 2 <= third * 13 && whole < .seconds(40)
        }
        #expect(isFast, "\(rounds)")
    }
}

extension PhonesAndCardsBesideDatesAcceptanceTests {
    static let publicWays = aboveALine + [phone("010 6552 9988", after: "14:32\n")]
        + ["+86 138 0013\n8000", "+7 912\n345-67-89", "+1 415\n555-0132"].map { phone($0) }
        + [card("4111111111111111", after: "No."), card("4111 1111 1111 1111", after: "Visa-"), card("4111 1111 1111 1111", then: "-12/28")]
        + twoCards.filter { !$0.text.contains("\r") }

    static func window(_ wanted: Sent) -> FrontContext {
        FrontContext(app: "Slack", source: .conversation(name: "general", messages: ["Ann: hello", wanted.text, "Bob: got it"]))
    }

    static func expect(_ wanted: Sent, in prompt: String, _ sent: String, _ redaction: Redaction, _ note: String) {
        #expect(sent.contains(wanted.sent) && !wanted.values.contains(where: sent.contains), "\(note): \(sent)")
        #expect(redaction.count == wanted.values.count && redaction.restore(sent) == prompt, "\(note): \(redaction.hidden)")
        #expect(redaction.restore("It is: " + wanted.sent) == "It is: " + wanted.text, "\(note): the answer")
    }

    @Test(arguments: publicWays)
    func aQuestionAndAReplyHideItAndTheAnswerHasItBack(_ wanted: Sent) throws {
        let front = Self.window(wanted)
        let question = Prompt.withFrontContextWithLayers("what is the number?", front, limit: 4000)
        let asked = try Cards.hidden(question)
        Self.expect(wanted, in: question.text, asked.sent, asked.redaction, "question")
        var context = ReplyContext(intent: "say yes", window: front.text(limit: 4000))
        context.windowIsConversation = true
        let reply = Prompt.replyMessageWithLayers(context)
        let replied = try Cards.hidden(reply)
        Self.expect(wanted, in: reply.text, replied.sent, replied.redaction, "reply")
        let typed = try Cards.hidden(PromptText("note this: " + wanted.text))
        Self.expect(wanted, in: "note this: " + wanted.text, typed.sent, typed.redaction, "typed")
    }

    @Test(arguments: publicWays)
    func aHandOffHidesItAndTheAnswerHasItBack(_ wanted: Sent) throws {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
        let rounds = [QuestionChat.Round(question: "what is the number?", answer: "It is above.")]
        let front = Self.window(wanted)
        let sent = ChatHandoff.markdown(rounds, front: front, limit: 4000, hiding: { redaction.hide(PromptText($0)) })
        let quoted = wanted.sent.replacingOccurrences(of: "\n", with: "\n> ")
        #expect(sent.contains("> " + quoted + "\n> Bob: got it") && !wanted.values.contains(where: sent.contains), "\(sent)")
        #expect(redaction.count == wanted.values.count, "\(redaction.hidden)")
        #expect(redaction.restore("It is: " + wanted.sent) == "It is: " + wanted.text)
    }

    @Test(arguments: publicWays)
    func anAICommandSendsThePlaceholderAndShowsTheNumber(_ wanted: Sent) async throws {
        var config = Config.default
        config.provider = .apple
        config.redaction = RedactionSettings(enabled: true)
        config.setOrder([OutputLanguage("ja")])
        let settled = config
        let model = StubAppleModel(answer: ["JA: 番号は " + wanted.sent.components(separatedBy: "\n")[0]])
        let converter = Converter(loadConfig: { settled }, appleModel: model)
        var final: ConversionUpdate?
        for try await update in converter.translateMode("the number: " + wanted.text, target: OutputLanguage("ja")) where update.isFinal { final = update }
        let request = try #require(model.requests.first)
        #expect(request.prompt.contains(wanted.sent) && !wanted.values.contains(where: request.prompt.contains), "\(request.prompt)")
        let shown = try #require(final?.result.translations.first).line.text
        #expect(!shown.contains("_1]") && final?.hidden == wanted.values.count, "\(shown)")
    }
}
