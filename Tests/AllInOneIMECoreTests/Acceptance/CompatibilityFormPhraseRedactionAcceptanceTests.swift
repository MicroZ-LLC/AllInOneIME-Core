import Testing
@testable import AllInOneIMECore

struct WrittenPhrase: Sendable, CustomTestStringConvertible {
    let word: String
    let written: String
    var testDescription: String { written }
}

@Suite
struct CompatibilityFormPhraseRedactionAcceptanceTests {
    static let fullWidthLetters: [WrittenPhrase] = [
        WrittenPhrase(word: "Project [May] Falcon", written: "Ｐroject [May] Falcon"),
        WrittenPhrase(word: "Project [May] Falcon", written: "Project [May] Ｆalcon"),
        WrittenPhrase(word: "Project [May] Falcon", written: "Ｐｒｏｊｅｃｔ [May] Ｆａｌｃｏｎ"),
    ]

    static let changedLengths: [WrittenPhrase] = [
        WrittenPhrase(word: "Cargo 5kg [May] Falcon", written: "Cargo 5㎏ [May] Falcon"),
        WrittenPhrase(word: "Room 1 [May] Falcon", written: "Room ① [May] Falcon"),
        WrittenPhrase(word: "Final [May] 5kg Falcon", written: "ﬁnal [May] 5㎏ Falcon"),
    ]

    static let asBefore: [WrittenPhrase] = [
        WrittenPhrase(word: "Project [May] Falcon", written: "Project [May] Falcon"),
        WrittenPhrase(word: "Launch [10:30] Falcon", written: "Launch [10:30] Falcon"),
        WrittenPhrase(word: "Launch 10:30 Falcon", written: "Launch １０：３０ Falcon"),
        WrittenPhrase(word: "Final [May] Falcon", written: "ﬁnal [May] Falcon"),
    ]

    static let besideOwnDate: [String] = ["Project [May] Falcon", "Ｐroject [May] Falcon"]

    static let withoutOwnDate: [WrittenPhrase] = [
        WrittenPhrase(word: "Project Falcon", written: "Project Falcon"),
        WrittenPhrase(word: "Project Falcon", written: "Ｐroject Ｆalcon"),
        WrittenPhrase(word: "Cargo 5kg Falcon", written: "Cargo 5㎏ Falcon"),
    ]

    func redaction(_ word: String) throws -> Redaction {
        try #require(Redaction(RedactionSettings(enabled: true, customWords: [word])))
    }

    func expectHiddenWhole(_ phrase: WrittenPhrase) throws {
        var redaction = try redaction(phrase.word)
        let text = "ﬁrst ① \(phrase.written) then ㎏ last"
        let sent = redaction.hide(text)
        #expect(sent == "ﬁrst ① [ITEM_1] then ㎏ last", "\(sent)")
        #expect(redaction.count == 1, "\(sent)")
        #expect(Array(redaction.restore("[ITEM_1]").utf16) == Array(phrase.written.utf16), "\(redaction.restore("[ITEM_1]"))")
        #expect(Array(redaction.restore(sent).utf16) == Array(text.utf16), "\(redaction.restore(sent))")
    }

    @Test(arguments: fullWidthLetters)
    func aPhraseWithItsOwnDateWrittenInFullWidthLettersIsHiddenWhole(phrase: WrittenPhrase) throws {
        try expectHiddenWhole(phrase)
    }

    @Test
    func aPhraseWithItsOwnTimeWrittenInFullWidthDigitsIsHiddenWhole() throws {
        try expectHiddenWhole(WrittenPhrase(word: "Launch [10:30] Falcon", written: "Launch [１０：３０] Falcon"))
    }

    @Test(arguments: changedLengths)
    func aPhraseWhoseFoldedLengthDiffersIsHiddenWholeAndRestoredAsWritten(phrase: WrittenPhrase) throws {
        try expectHiddenWhole(phrase)
    }

    @Test(arguments: asBefore)
    func aPhraseTheSearchAlreadyMatchesWholeStaysHiddenWhole(phrase: WrittenPhrase) throws {
        try expectHiddenWhole(phrase)
    }

    @Test(arguments: besideOwnDate)
    func aTranscriptTimeBesideThePhrasesOwnDateStaysOutside(written: String) throws {
        var redaction = try redaction("Project [May] Falcon")
        let spoken = written.replacingOccurrences(of: "[May] ", with: "[May] [14:32] ")
        let sent = redaction.hide("before \(spoken) after")
        #expect(sent.hasPrefix("before [ITEM_1] [14:32]") && sent.hasSuffix("after"), "\(sent)")
        #expect(!sent.contains("May") && !sent.contains("alcon"), "\(sent)")
        #expect(Array(redaction.restore("[ITEM_1]").utf16) == Array(written.utf16), "\(redaction.restore("[ITEM_1]"))")
    }

    @Test(arguments: withoutOwnDate)
    func aTranscriptTimeInsideAPhraseThatHasNoneStaysOutside(phrase: WrittenPhrase) throws {
        var redaction = try redaction(phrase.word)
        let spoken = phrase.written.replacingOccurrences(of: " Ｆalcon", with: " [14:32] Ｆalcon")
            .replacingOccurrences(of: " Falcon", with: " [14:32] Falcon")
        let sent = redaction.hide("before \(spoken) after")
        #expect(sent.hasPrefix("before [ITEM_1] [14:32]") && sent.hasSuffix("after"), "\(sent)")
        #expect(!sent.contains("alcon"), "\(sent)")
        #expect(Array(redaction.restore("[ITEM_1]").utf16) == Array(phrase.written.utf16), "\(redaction.restore("[ITEM_1]"))")
    }
}
