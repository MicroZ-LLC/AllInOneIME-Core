import AllInOneIMETestSupport
import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct QuestionScreenshotDatesTests {
    enum Shot: CaseIterable, Sendable {
        case undatedChat, datedChat, oneSide, errorDialog

        var saysUndated: Bool { self == .undatedChat }

        var lines: [RecognizedLine] {
            let dates = MessageDatesTests()
            switch self {
            case .undatedChat:
                return [dates.them("lunch tomorrow?", y: 0.2), dates.me("sounds good", y: 0.3)]
            case .datedChat:
                return [dates.centred("昨天 14:32", y: 0.1), dates.them("lunch tomorrow?", y: 0.2), dates.me("sounds good", y: 0.3)]
            case .oneSide:
                return [dates.them("fn main", y: 0.2), dates.them("let total = 0", y: 0.4)]
            case .errorDialog:
                return [dates.centred("Something went wrong", y: 0.2), dates.centred("Error 42", y: 0.4)]
            }
        }

        var text: ScreenText { ScreenText(lines: lines) }
    }

    enum Destination: CaseIterable, Sendable {
        case agent, copy

        var value: ChatHandoff.Destination { self == .agent ? .claudeCode : .copy }
    }

    let screens = QuestionScreenshotTests()

    func times(_ part: String, in whole: String) -> Int {
        whole.components(separatedBy: part).count - 1
    }

    func outsideTheScreenshotTags(_ input: String) -> String {
        input.replacingOccurrences(of: #"<screenshot_text>[\s\S]*?</screenshot_text>"#, with: "", options: .regularExpression)
    }

    func outsideTheQuotes(_ prompt: String) -> String {
        prompt.components(separatedBy: "\n").filter { !$0.hasPrefix(">") }.joined(separator: "\n")
    }

    func quoted(_ text: String) -> String {
        "**Screenshot text:**\n\n" + text.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
    }

    func expectNote(_ expected: Bool, in input: String) {
        let count = expected ? 1 : 0
        #expect(times(Prompt.undatedMessages, in: input) == count, "\(input)")
        #expect(times(Prompt.undatedMessages, in: outsideTheScreenshotTags(input)) == count, "\(input)")
    }

    func answer(_ c: Composer, id: Int) {
        _ = c.receive(ConversionResult(versions: [CandidateLine("An answer.")]), isFinal: true, id: id)
    }

    func asked(_ question: String, screenshot: ScreenText?) throws -> (composer: Composer, input: String) {
        let c = screens.composer(sees: true)
        screens.questionDraft(c, question)
        if let screenshot { screens.pasteScreenshot(c, text: screenshot) }
        let effects = c.handleKeyDown(enterKey).effects
        let input = try #require(MessageDatesTests().input(effects), "\(effects)")
        answer(c, id: 1)
        return (c, input)
    }

    func followUp(_ c: Composer, _ instruction: String, screenshot: ScreenText) throws -> String {
        screens.type(instruction, c)
        screens.pasteScreenshot(c, text: screenshot)
        let effects = c.handleKeyDown(enterKey).effects
        try #require(effects.contains { if case .startRefine = $0 { true } else { false } }, "\(effects)")
        let sent = Converter.withScreenshots(c.refinements, c.questionConversation)
        return try #require(sent.last?.instruction)
    }

    func handedOn(_ c: Composer, to destination: Destination) throws -> String {
        let effects = c.handOff(to: destination.value)
        let prompts = effects.compactMap { effect -> String? in
            switch effect {
            case let .copy(text): text
            case let .continueInClaudeCode(prompt): prompt
            default: nil
            }
        }
        return try #require(prompts.first, "\(effects)")
    }

    @Test(arguments: Shot.allCases)
    func aQuestionSaysWhenItsChatScreenshotHasNoDate(_ shot: Shot) throws {
        let input = try asked("what did they mean", screenshot: shot.text).input
        #expect(input.hasPrefix("what did they mean"), "\(input)")
        #expect(input.contains("<screenshot_text>\n\(shot.text.text)\n</screenshot_text>"), "\(input)")
        expectNote(shot.saysUndated, in: input)
    }

    @Test(arguments: Shot.allCases)
    func aFollowUpSaysWhenItsChatScreenshotHasNoDate(_ shot: Shot) throws {
        let c = try asked("what is rust", screenshot: nil).composer
        let sent = try followUp(c, "and this", screenshot: shot.text)
        #expect(sent.hasPrefix("and this"), "\(sent)")
        #expect(sent.contains("<screenshot_text>\n\(shot.text.text)\n</screenshot_text>"), "\(sent)")
        expectNote(shot.saysUndated, in: sent)
    }

    @Test(arguments: Shot.allCases, Destination.allCases)
    func aHandedOnQuestionSaysWhenItsChatScreenshotHasNoDate(_ shot: Shot, _ destination: Destination) throws {
        let c = try asked("what did they mean", screenshot: shot.text).composer
        let prompt = try handedOn(c, to: destination)
        #expect(times("**Screenshot text:**", in: prompt) == 1, "\(prompt)")
        #expect(prompt.contains(quoted(shot.text.text)), "\(prompt)")
        #expect(prompt.contains("**Q:** what did they mean\n\n**A:** An answer."), "\(prompt)")
        #expect(!prompt.contains("<screenshot_text>"), "\(prompt)")
        let count = shot.saysUndated ? 1 : 0
        #expect(times(Prompt.undatedMessages, in: prompt) == count, "\(prompt)")
        #expect(times(Prompt.undatedMessages, in: outsideTheQuotes(prompt)) == count, "\(prompt)")
    }

    @Test(arguments: Shot.allCases, Destination.allCases)
    func aHandOffSaysWhenAFollowUpsChatScreenshotHasNoDate(_ shot: Shot, _ destination: Destination) throws {
        let c = try asked("what is rust", screenshot: nil).composer
        _ = try followUp(c, "and this", screenshot: shot.text)
        answer(c, id: 2)
        let prompt = try handedOn(c, to: destination)
        #expect(prompt.contains("what is rust") && prompt.contains("and this"), "\(prompt)")
        let count = shot.saysUndated ? 1 : 0
        #expect(times(Prompt.undatedMessages, in: prompt) == count, "\(prompt)")
        #expect(times(Prompt.undatedMessages, in: outsideTheQuotes(outsideTheScreenshotTags(prompt))) == count, "\(prompt)")
    }

    @Test(FrontContextSwitchedOn())
    func aReplyStillSaysItOnce() throws {
        let input = try MessageDatesTests().replyWithScreenshot(Shot.undatedChat.lines)
        #expect(times(Prompt.undatedMessages, in: input) == 1, "\(input)")
    }
}
