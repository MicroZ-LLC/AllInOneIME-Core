import Testing
@testable import AllInOneIMECore

struct OverlappingPhrases: Sendable, CustomTestStringConvertible {
    let words: [String]
    let written: String
    var testDescription: String { "\(words.joined(separator: " + ")): \(written)" }

    var reversed: OverlappingPhrases { OverlappingPhrases(words: words.reversed(), written: written) }
}

@Suite
struct OverlappingPhraseRedactionAcceptanceTests {
    static let after = ["Project [May] Falcon", "Project Falcon North"]
    static let before = ["Project [May] Falcon", "North Project Falcon"]

    static let tail = ["Project [May] Falcon", "Falcon North"]

    static let repeatedLastWord: [OverlappingPhrases] = [
        OverlappingPhrases(words: ["Project [internal]"], written: "Project [internal] [internal]"),
        OverlappingPhrases(words: ["Project [May]"], written: "Project [May] [May]"),
    ]

    static let overlapping: [OverlappingPhrases] = [
        OverlappingPhrases(words: after, written: "Project [May] Falcon North"),
        OverlappingPhrases(words: after, written: "Ｐroject [May] Ｆalcon Ｎorth"),
        OverlappingPhrases(words: before, written: "North Project [May] Falcon"),
        OverlappingPhrases(words: before, written: "Ｎorth Ｐroject [May] Ｆalcon"),
        OverlappingPhrases(words: tail, written: "Project [May] Falcon North"),
        OverlappingPhrases(words: tail, written: "Ｐroject [May] Ｆalcon Ｎorth"),
    ].flatMap { [$0, $0.reversed] }

    func redaction(_ words: [String]) throws -> Redaction {
        try #require(Redaction(RedactionSettings(enabled: true, customWords: words)))
    }

    func expectNothingOfThePhrases(in sent: String) {
        for piece in ["May", "roject", "alcon", "orth"] { #expect(!sent.contains(piece), "\(piece) in: \(sent)") }
    }

    @Test(arguments: overlapping)
    func aDateOfOnePhraseIsNotSentWhenAnOverlappingPhraseReadsItAsATime(phrases: OverlappingPhrases) throws {
        var redaction = try redaction(phrases.words)
        let text = "before \(phrases.written) after"
        let sent = redaction.hide(text)
        expectNothingOfThePhrases(in: sent)
        #expect(sent.hasPrefix("before [ITEM_") && sent.hasSuffix("] after"), "\(sent)")
        #expect(Array(redaction.restore(sent).utf16) == Array(text.utf16), "\(redaction.restore(sent))")
    }

    @Test(arguments: [after, Array(after.reversed())])
    func aTranscriptTimeThatBelongsToNoPhraseStaysOutsideBesideTheOwnDate(words: [String]) throws {
        var redaction = try redaction(words)
        let sent = redaction.hide("before Project [May] Falcon [14:32] North after")
        expectNothingOfThePhrases(in: sent)
        #expect(sent.hasPrefix("before [ITEM_1] [14:32]") && sent.hasSuffix("after"), "\(sent)")
        #expect(redaction.restore("[ITEM_1]") == "Project [May] Falcon North", "\(redaction.restore("[ITEM_1]"))")
    }

    @Test(arguments: [after, Array(after.reversed())])
    func aTranscriptTimeInTheLongerPhraseAloneStaysOutside(words: [String]) throws {
        var redaction = try redaction(words)
        let sent = redaction.hide("before Project Falcon [14:32] North after")
        expectNothingOfThePhrases(in: sent)
        #expect(sent.hasPrefix("before [ITEM_1] [14:32]") && sent.hasSuffix("after"), "\(sent)")
        #expect(redaction.restore("[ITEM_1]") == "Project Falcon North", "\(redaction.restore("[ITEM_1]"))")
    }

    @Test(arguments: repeatedLastWord)
    func aPhraseWhoseBracketIsWrittenOnceMoreAfterItIsHidden(phrases: OverlappingPhrases) throws {
        var redaction = try redaction(phrases.words)
        let text = "before \(phrases.written) after"
        let sent = redaction.hide(text)
        #expect(!sent.contains("roject") && sent.hasPrefix("before [ITEM_1]") && sent.hasSuffix("after"), "\(sent)")
        #expect(sent.components(separatedBy: "[").count <= 3, "the phrase's own bracket went out: \(sent)")
        #expect(Array(redaction.restore(sent).utf16) == Array(text.utf16), "\(redaction.restore(sent))")
    }

    @Test(arguments: ["Project [internal]", "Project [May]"])
    func aTranscriptTimeRightAfterSuchAPhraseStaysOutside(phrase: String) throws {
        var redaction = try redaction([phrase])
        let text = "before \(phrase) [09:47] after"
        let sent = redaction.hide(text)
        #expect(sent == "before [ITEM_1] [09:47] after", "\(sent)")
        #expect(redaction.restore(sent) == text, "\(redaction.restore(sent))")
    }
}
