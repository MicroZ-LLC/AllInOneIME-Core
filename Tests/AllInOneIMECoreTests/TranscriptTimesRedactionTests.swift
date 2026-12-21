import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct SplitValue: Sendable, CustomTestStringConvertible {
    let name: String
    let first: String
    let second: String
    let pieces: [String]
    var testDescription: String { name }
}

@Suite
struct TranscriptTimesRedactionTests {
    static let splitValues: [SplitValue] = [
        SplitValue(name: "phone", first: "212 555", second: "0100", pieces: ["212", "555", "0100"]),
        SplitValue(name: "chinese mobile", first: "138 0013", second: "8000", pieces: ["138", "0013", "8000"]),
        SplitValue(name: "landline", first: "010 6552", second: "9988", pieces: ["010", "6552", "9988"]),
        SplitValue(name: "international phone", first: "+44 20 7946", second: "0958", pieces: ["+44", "7946", "0958"]),
        SplitValue(name: "card", first: "4111 1111", second: "1111 1111", pieces: ["4111", "1111"]),
        SplitValue(name: "wrapped API key", first: "sk-ant-api03-Ab3dEf6hIj9kLm2nOp5q", second: "Rs8tUv1wXy4z",
                   pieces: ["Ab3dEf6hIj9kLm2nOp5q", "Rs8tUv1wXy4z"]),
        SplitValue(name: "wrapped GitHub token", first: "ghp_AbCdEf1234567890Gh", second: "IjKl1234567890MnOp",
                   pieces: ["AbCdEf1234567890Gh", "IjKl1234567890MnOp"]),
        SplitValue(name: "private key", first: "-----BEGIN RSA PRIVATE KEY----- MIIBOgIBAAJBAKj34",
                   second: "GkxFhD90vcNLYLInFEX6 -----END RSA PRIVATE KEY-----",
                   pieces: ["MIIBOgIBAAJBAKj34", "GkxFhD90vcNLYLInFEX6"]),
        SplitValue(name: "custom word of two words", first: "about Project", second: "Falcon tomorrow",
                   pieces: ["Project", "Falcon"]),
    ]

    static let timeLines: [[String]] = [["14:32"], ["昨天", "14:32"], ["Yesterday 9:10 PM"]]

    static let unsplitValues: [String] = [
        "212-555-0100", "+44 20 7946 0958", "4111 1111 1111 1111", "sk-ant-api03-Ab3dEf6hIj9kLm2nOp5qRs8t",
        "ann.lee@example.com", "192.168.1.10", "Project Falcon",
    ]

    static let centredValues: [String] = ["212-555-0100", "192.168.1.10"]

    static let valuesAfterDigits: [String] = ["4111 1111 1111 1111", "212 555 0100", "192.168.1.10"]

    static let dayWordLines: [[String]] = [["昨天"], ["昨天", "14:32"], ["昨天 14:32"]]

    let settings = RedactionSettings(enabled: true, customWords: ["Project Falcon"])
    let image = PromptImage(data: Data([0xFF, 0xD8, 0xFF, 0x01, 0x02]), mediaType: "image/jpeg")

    func line(_ text: String, x: Double, y: Double, width: Double = 0.3) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: x, y: y, width: width, height: 0.03), confidence: 0.9)
    }

    func them(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.05, y: y) }
    func centred(_ text: String, y: Double) -> RecognizedLine { line(text, x: 0.4, y: y, width: 0.2) }

    func times(_ texts: [String], from y: Double) -> [RecognizedLine] {
        texts.enumerated().map { centred($0.element, y: y + 0.05 * Double($0.offset)) }
    }

    func splitText(_ value: SplitValue, times between: [String]) -> String {
        ScreenText(lines: [them("hello there", y: 0.10), them(value.first, y: 0.20)] + times(between, from: 0.30)
            + [them(value.second, y: 0.45), them("see you soon", y: 0.55)]).text
    }

    func harmlessText(times between: [String]) -> String {
        ScreenText(lines: times(between, from: 0.05) + [them("lunch at noon?", y: 0.20)] + times(between, from: 0.30)
            + [them("sounds good to me", y: 0.45)]).text
    }

    func questionPrompt(_ text: String) -> PromptText {
        Prompt.withScreenshotWithLayers("what did they say", text)
    }

    func replyPrompt(_ text: String) -> PromptText {
        Prompt.replyMessageWithLayers(ReplyContext(screenshot: text))
    }

    func hidden(_ prompt: PromptText, with custom: RedactionSettings? = nil) throws -> (sent: String, redaction: Redaction) {
        var redaction = try #require(Redaction(custom ?? settings))
        let sent = redaction.hide(prompt)
        return (sent, redaction)
    }

    func handOffPrompt(_ text: String, hiding hide: (String) -> String) -> String {
        ChatHandoff.prompt([QuestionChat.Round(question: "what did they say", answer: "")], screenshot: text, hiding: hide)
    }

    func handOff(_ text: String, with custom: RedactionSettings? = nil) throws -> (sent: String, count: Int) {
        let verdict = Egress.check(to: .handOff, settings: custom ?? settings, composing: { handOffPrompt(text, hiding: $0) })
        let unhidden = handOffPrompt(text, hiding: { $0 })
        let sent = try #require(verdict.sent([unhidden])?.first)
        return (sent, verdict.hiddenCount)
    }

    func conversation(_ text: String) -> QuestionConversation {
        var conversation = QuestionConversation(web: .open)
        conversation.attachments = [0: .init(text: text, image: image)]
        return conversation
    }

    func expectNoPiece(_ value: SplitValue, in sent: String) {
        for piece in value.pieces {
            #expect(!sent.contains(piece), "\(piece) in: \(sent)")
        }
    }

    func expectTimes(_ between: [String], in sent: String) {
        for time in between {
            #expect(sent.contains(time), "\(time) missing from: \(sent)")
        }
    }

    @Test(arguments: splitValues, timeLines)
    func aValueSplitAroundATimeIsHiddenInAQuestionPrompt(value: SplitValue, between: [String]) throws {
        let plain = try hidden(questionPrompt(splitText(value, times: [])))
        try #require(plain.redaction.count > 0)
        for piece in value.pieces { try #require(!plain.sent.contains(piece), "\(plain.sent)") }
        let timed = try hidden(questionPrompt(splitText(value, times: between)))
        expectNoPiece(value, in: timed.sent)
        expectTimes(between, in: timed.sent)
        #expect(timed.sent.contains("hello there") && timed.sent.contains("see you soon"), "\(timed.sent)")
    }

    @Test(arguments: splitValues, timeLines)
    func aValueSplitAroundATimeIsHiddenInAReplyPrompt(value: SplitValue, between: [String]) throws {
        let plain = try hidden(replyPrompt(splitText(value, times: [])))
        try #require(plain.redaction.count > 0)
        for piece in value.pieces { try #require(!plain.sent.contains(piece), "\(plain.sent)") }
        let timed = try hidden(replyPrompt(splitText(value, times: between)))
        expectNoPiece(value, in: timed.sent)
        expectTimes(between, in: timed.sent)
        #expect(timed.sent.contains("hello there") && timed.sent.contains("see you soon"), "\(timed.sent)")
        #expect(timed.redaction.count == plain.redaction.count, "\(timed.sent)")
    }

    @Test(arguments: splitValues, timeLines)
    func aValueSplitAroundATimeIsHiddenInAHandOff(value: SplitValue, between: [String]) throws {
        let plain = try handOff(splitText(value, times: []))
        try #require(plain.count > 0)
        for piece in value.pieces { try #require(!plain.sent.contains(piece), "\(plain.sent)") }
        let timed = try handOff(splitText(value, times: between))
        expectNoPiece(value, in: timed.sent)
        expectTimes(between, in: timed.sent)
        #expect(timed.sent.contains("hello there") && timed.sent.contains("see you soon"), "\(timed.sent)")
        #expect(timed.count == plain.count, "\(timed.sent)")
    }

    @Test(arguments: splitValues, timeLines)
    func aTimeDoesNotChangeTheHiddenCountSoTheImageStaysBack(value: SplitValue, between: [String]) throws {
        let plainText = splitText(value, times: [])
        let timedText = splitText(value, times: between)
        let plain = try hidden(questionPrompt(plainText))
        let timed = try hidden(questionPrompt(timedText))
        try #require(plain.redaction.count > 0)
        try #require(Converter.images(conversation(plainText), hidden: plain.redaction.count).isEmpty)
        #expect(timed.redaction.count == plain.redaction.count, "\(timed.sent)")
        #expect(Converter.images(conversation(timedText), hidden: timed.redaction.count).isEmpty, "\(timed.sent)")
        let result = Converter.hiddenAndImages(timed.redaction, conversation(timedText))
        #expect(result.0 == plain.redaction.count && result.1.isEmpty, "\(timed.sent)")
    }

    @Test(arguments: splitValues, timeLines)
    func aRestoredPlaceholderCarriesNoTime(value: SplitValue, between: [String]) throws {
        let timed = try hidden(questionPrompt(splitText(value, times: between)))
        try #require(!timed.redaction.hidden.isEmpty, "\(timed.sent)")
        for entry in timed.redaction.hidden {
            let restored = timed.redaction.restore(entry.placeholder)
            #expect(restored != entry.placeholder, "\(timed.sent)")
            for time in between + ["[14:32]", "14:32]"] {
                #expect(!restored.contains(time), "\(restored)")
            }
        }
    }

    @Test(arguments: timeLines)
    func aHarmlessChatWithTimesIsUnchangedAndKeepsItsImage(between: [String]) throws {
        let text = harmlessText(times: between)
        for prompt in [questionPrompt(text), replyPrompt(text)] {
            let result = try hidden(prompt)
            #expect(result.sent == prompt.text)
            #expect(result.redaction.count == 0)
            expectTimes(between, in: result.sent)
            let images = Converter.hiddenAndImages(result.redaction, conversation(text))
            #expect(images.0 == 0 && images.1 == [0: image])
        }
        let sent = try handOff(text)
        #expect(sent.sent == handOffPrompt(text, hiding: { $0 }))
        #expect(sent.count == 0)
    }

    @Test(arguments: unsplitValues, timeLines)
    func aValueOnOneLineIsHiddenWithTimesAround(value: String, between: [String]) throws {
        let text = ScreenText(lines: times(between, from: 0.05) + [them(value, y: 0.20)] + times(between, from: 0.30)
            + [them("see you soon", y: 0.45)]).text
        for prompt in [questionPrompt(text), replyPrompt(text)] {
            let result = try hidden(prompt)
            #expect(!result.sent.contains(value), "\(result.sent)")
            #expect(result.redaction.count == 1, "\(result.sent)")
            #expect(result.redaction.hidden.map(\.value) == [value])
            expectTimes(between, in: result.sent)
        }
        let sent = try handOff(text)
        #expect(!sent.sent.contains(value), "\(sent.sent)")
        #expect(sent.count == 1, "\(sent.sent)")
        expectTimes(between, in: sent.sent)
    }

    @Test(arguments: centredValues)
    func aCentredLineThatIsReallyAValueIsNotSentInTheOpen(value: String) throws {
        let text = ScreenText(lines: [them("here it is", y: 0.10), centred(value, y: 0.20), them("see you soon", y: 0.30)]).text
        for prompt in [questionPrompt(text), replyPrompt(text)] {
            let result = try hidden(prompt)
            #expect(!result.sent.contains(value), "\(result.sent)")
        }
        let sent = try handOff(text)
        #expect(!sent.sent.contains(value), "\(sent.sent)")
    }

    @Test(arguments: valuesAfterDigits, timeLines)
    func aValueFoundAfterATimeStaysHiddenWhenTheMessageBeforeEndsInDigits(value: String, between: [String]) throws {
        let text = ScreenText(lines: [them("room 12", y: 0.10)] + times(between, from: 0.20) + [them(value, y: 0.35)]).text
        for prompt in [questionPrompt(text), replyPrompt(text)] {
            let result = try hidden(prompt)
            #expect(!result.sent.contains(value), "\(result.sent)")
        }
        let sent = try handOff(text)
        #expect(!sent.sent.contains(value), "\(sent.sent)")
    }

    @Test(arguments: dayWordLines)
    func aCustomWordThatIsInATimeLineIsNotSent(between: [String]) throws {
        let custom = RedactionSettings(enabled: true, customWords: ["昨天"])
        let text = ScreenText(lines: times(between, from: 0.10) + [them("lunch at noon?", y: 0.25)]).text
        for prompt in [questionPrompt(text), replyPrompt(text)] {
            let result = try hidden(prompt, with: custom)
            #expect(!result.sent.contains("昨天"), "\(result.sent)")
        }
        let sent = try handOff(text, with: custom)
        #expect(!sent.sent.contains("昨天"), "\(sent.sent)")
    }

    @Test(arguments: timeLines)
    func aSplitPhoneInATranscriptFlattenedToOneLineIsHidden(between: [String]) throws {
        let value = SplitValue(name: "phone", first: "212 555", second: "0100", pieces: ["0100"])
        var plain = try #require(Redaction(settings))
        let untimed = plain.hide(Composer.oneLine(splitText(value, times: [])))
        try #require(!untimed.contains("0100"), "\(untimed)")
        var redaction = try #require(Redaction(settings))
        let sent = redaction.hide(Composer.oneLine(splitText(value, times: between)))
        #expect(!sent.contains("0100"), "\(sent)")
    }
}
