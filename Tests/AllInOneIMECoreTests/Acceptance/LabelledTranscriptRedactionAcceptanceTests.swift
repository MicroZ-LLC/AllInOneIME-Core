import CoreGraphics
import Testing
@testable import AllInOneIMECore

struct LabelledSplit: Sendable, CustomTestStringConvertible {
    let name: String
    let first: String
    let second: String
    let pieces: [String]
    var testDescription: String { name }
}

@Suite
struct LabelledTranscriptRedactionAcceptanceTests {
    static let splits: [LabelledSplit] = [
        LabelledSplit(name: "phone", first: "212 555", second: "0100", pieces: ["212", "555", "0100"]),
        LabelledSplit(name: "card", first: "4111 1111", second: "1111 1111", pieces: ["4111", "1111"]),
        LabelledSplit(name: "hidden phrase", first: "Project", second: "Falcon", pieces: ["Project", "Falcon"]),
    ]

    static let timeLines: [[String]] = [[], ["14:32"]]
    static let speakers: [ChatTranscript.Speaker] = [.them, .me]
    static let bracketedPhrases = ["Project [May] Falcon", "Falcon [14:32] Two"]

    func line(_ text: String, x: Double, y: Double, width: Double = 0.3) -> RecognizedLine {
        RecognizedLine(text: text, box: CGRect(x: x, y: y, width: width, height: 0.03), confidence: 0.9)
    }

    func message(_ speaker: ChatTranscript.Speaker, _ text: String, y: Double) -> RecognizedLine {
        line(text, x: speaker == .me ? 0.65 : 0.05, y: y)
    }

    func chat(_ value: LabelledSplit, from first: ChatTranscript.Speaker, then second: ChatTranscript.Speaker,
              times: [String]) -> ScreenText {
        let other: ChatTranscript.Speaker = first == .me ? .them : .me
        return ScreenText(lines: [message(other, "hello there", y: 0.05), message(first, value.first, y: 0.20)]
            + times.map { line($0, x: 0.4, y: 0.32, width: 0.2) }
            + [message(second, value.second, y: 0.45), message(other, "see you soon", y: 0.60)])
    }

    func replyPrompt(_ screen: ScreenText) -> PromptText {
        Prompt.replyMessageWithLayers(ReplyContext.make(intent: "", selection: nil, message: nil, screen: screen,
                                                        field: nil, provider: .anthropic))
    }

    func hide(_ prompt: PromptText, words: [String] = ["Project Falcon"]) throws -> (sent: String, count: Int) {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true, customWords: words)))
        let sent = redaction.hide(prompt)
        return (sent, redaction.count)
    }

    @Test(arguments: splits, timeLines)
    func aValueOneSpeakerSplitOverTwoMessagesIsHidden(value: LabelledSplit, times: [String]) throws {
        for speaker in Self.speakers {
            let other = speaker == .me ? "them" : "me"
            let prompt = replyPrompt(chat(value, from: speaker, then: speaker, times: times))
            try #require(prompt.text.contains("\(speaker.rawValue): \(value.first)\n"), "\(prompt.text)")
            let result = try hide(prompt)
            for piece in value.pieces { #expect(!result.sent.contains(piece), "\(piece) in: \(result.sent)") }
            #expect(result.count > 0, "\(result.sent)")
            #expect(result.sent.contains("\(other): hello there\n"), "\(result.sent)")
            #expect(result.sent.contains("\(other): see you soon"), "\(result.sent)")
            for time in times { #expect(result.sent.contains("[\(time)]"), "\(result.sent)") }
        }
    }

    @Test(arguments: splits, timeLines)
    func thePiecesOfTwoDifferentSpeakersAreLeftAsTheyAre(value: LabelledSplit, times: [String]) throws {
        for speaker in Self.speakers {
            let next: ChatTranscript.Speaker = speaker == .me ? .them : .me
            let prompt = replyPrompt(chat(value, from: speaker, then: next, times: times))
            let time = times.map { "[\($0)] " }.joined()
            let result = try hide(prompt)
            #expect(result.sent == prompt.text)
            #expect(result.count == 0, "\(result.sent)")
            #expect(result.sent.contains("\(speaker.rawValue): \(value.first)\n"), "\(result.sent)")
            #expect(result.sent.contains("\(next.rawValue): \(time)\(value.second)\n"), "\(result.sent)")
        }
    }

    @Test(arguments: bracketedPhrases)
    func aHiddenPhraseHoldingABracketedDateOrTimeIsHiddenWhole(phrase: String) throws {
        let result = try hide(PromptText("please ship \(phrase) after lunch"), words: [phrase])
        for piece in phrase.split(separator: " ") { #expect(!result.sent.contains(piece), "\(piece) in: \(result.sent)") }
        #expect(result.count == 1, "\(result.sent)")
        #expect(result.sent.hasPrefix("please ship ") && result.sent.hasSuffix(" after lunch"), "\(result.sent)")
    }

    @Test(arguments: [("Project", "[May] Falcon"), ("Project [May]", "Falcon")], timeLines)
    func aBracketedPhraseOneSpeakerSplitOverTwoMessagesIsHidden(parts: (String, String), times: [String]) throws {
        let value = LabelledSplit(name: "bracketed phrase", first: parts.0, second: parts.1, pieces: ["Project", "May", "Falcon"])
        let prompt = replyPrompt(chat(value, from: .them, then: .them, times: times))
        let time = times.map { "[\($0)] " }.joined()
        try #require(prompt.text.contains("them: \(value.first)\nthem: \(time)\(value.second)\n"), "\(prompt.text)")
        let result = try hide(prompt, words: ["Project [May] Falcon"])
        for piece in value.pieces { #expect(!result.sent.contains(piece), "\(piece) in: \(result.sent)") }
        #expect(result.count > 0, "\(result.sent)")
        #expect(result.sent.contains("me: hello there\n"), "\(result.sent)")
        #expect(result.sent.contains("me: see you soon"), "\(result.sent)")
        for time in times { #expect(result.sent.contains("[\(time)]"), "\(result.sent)") }
    }

    @Test
    func aTimeTheTranscriptAddedBesideAValueIsStillSent() throws {
        let screen = ScreenText(lines: [message(.me, "your number?", y: 0.05), line("14:32", x: 0.4, y: 0.20, width: 0.2),
                                        message(.them, "212-555-0100", y: 0.35)])
        let result = try hide(replyPrompt(screen), words: Self.bracketedPhrases)
        #expect(!result.sent.contains("212-555-0100"), "\(result.sent)")
        #expect(result.sent.contains("them: [14:32] [PHONE_1]"), "\(result.sent)")
    }
}
