import Foundation
import Testing
@testable import AllInOneIMECore

struct OverlappingFindsHiddenAsOneAcceptanceTests {
    typealias Sent = NumbersUnderEachOtherAcceptanceTests.Sent

    struct Overlap: Sendable, CustomTestStringConvertible {
        let words: [String]
        let text: String

        var testDescription: String { "\(words.joined(separator: " + ")): \(text)" }
    }

    static let key = "sk-\u{70}roj-4f9Qx2LmN8pR7tV1wZ3yB6"

    static let overlaps = [
        Overlap(words: ["Falcon 415"], text: "Falcon 415 555 2671"),
        Overlap(words: ["Falcon +1 415"], text: "Falcon +1 415 555 2671"),
        Overlap(words: ["2671 Falcon"], text: "415 555 2671 Falcon"),
        Overlap(words: ["Falcon 4111"], text: "Falcon 4111 1111 1111 1111"),
        Overlap(words: ["1111 Falcon"], text: "4111 1111 1111 1111 Falcon"),
        Overlap(words: ["Falcon 415", "2671 North"], text: "Falcon 415 555 2671 North"),
        Overlap(words: ["Falcon bob"], text: "Falcon bob@acme.com"),
        Overlap(words: ["com Falcon"], text: "bob@acme.com Falcon"),
        Overlap(words: ["Falcon sk"], text: "Falcon " + key),
    ]
    static let joinedByAWord = [
        Overlap(words: ["com 415"], text: "bob@acme.com 415 555 2671"),
        Overlap(words: ["2671 bob"], text: "415 555 2671 bob@acme.com"),
        Overlap(words: ["2671 sk"], text: "415 555 2671 " + key),
    ]

    static func expectHiddenAsOne(_ text: String, words: [String]) throws {
        let whole = "before \(text) after"
        let sent = try Sent(whole, words: words)
        let left = try #require(try Sent.placeholders(in: sent.text).first, "\(sent.text)")
        #expect((sent.text as NSString).replacingCharacters(in: left, with: "") == "before  after", "\(whole) went out as \(sent.text)")
        #expect(sent.redaction.restore(sent.text) == whole)
    }

    @Test(arguments: overlaps)
    func aWordThatOverlapsAnotherFindIsHiddenWithIt(_ overlap: Overlap) throws {
        for words in [overlap.words, overlap.words.reversed(), overlap.words + ["Atlas"], ["Atlas"] + overlap.words] {
            try Self.expectHiddenAsOne(overlap.text, words: words)
        }
    }

    @Test(arguments: joinedByAWord)
    func ofTwoFindsThatAWordJoinsNoLetterOrDigitGoesOut(_ overlap: Overlap) throws {
        for words in [overlap.words, overlap.words + ["Atlas"]] {
            let sent = try Sent(overlap.text, words: words)
            let shown = zip(overlap.text.utf16, sent.isHidden).filter { !$1 }.map(\.0)
            #expect(shown.allSatisfy { $0 == 0x20 } && sent.isHidden.count == overlap.text.utf16.count, "\(sent.text)")
            #expect(sent.redaction.restore(sent.text) == overlap.text)
        }
    }

    @Test(arguments: joinedByAWord)
    func twoFindsThatAWordJoinsComeBackAndNoPlaceholderHasTwoValues(_ overlap: Overlap) throws {
        let whole = "before \(overlap.text) after"
        let sent = try Sent(whole, words: overlap.words)
        let hidden = sent.redaction.hidden
        #expect(!hidden.isEmpty && Set(hidden.map(\.placeholder)).count == hidden.count, "\(hidden)")
        #expect(sent.redaction.restore(sent.text) == whole, "\(sent.text)")
    }

    @Test(arguments: ["+1 415 555 2671@acme.com", "415-555-2671@acme.com", "4111-1111-1111-1111@acme.com"])
    func anEmailAddressThatOverlapsANumberIsHiddenWithIt(_ text: String) throws {
        try Self.expectHiddenAsOne(text, words: [])
    }
}
