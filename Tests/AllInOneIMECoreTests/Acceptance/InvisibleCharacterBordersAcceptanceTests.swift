import Foundation
import Testing
@testable import AllInOneIMECore

struct InvisibleCharacterBordersAcceptanceTests {
    typealias Sent = NumbersUnderEachOtherAcceptanceTests.Sent

    static let borders = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}", "\u{AD}", "\u{200E}", "\u{202A}", "\u{202D}", "\u{202C}"]

    struct Bordered: Sendable, CustomTestStringConvertible {
        let parts: [String]
        let hidden: [String]
        var words: [String] = []

        var testDescription: String { parts.joined(separator: "|") }
    }

    static let bordered = [
        Bordered(parts: ["tel", "13812345678"], hidden: ["13812345678"]),
        Bordered(parts: ["mobile", "13812345678", ""], hidden: ["13812345678"]),
        Bordered(parts: ["John", "+14155552671"], hidden: ["+14155552671"]),
        Bordered(parts: ["+14155552671", "John"], hidden: ["+14155552671"]),
        Bordered(parts: ["138 1234 5678", "2 people"], hidden: ["138 1234 5678"]),
        Bordered(parts: ["10.0.0.12", "10.0.0.13"], hidden: ["10.0.0.12", "10.0.0.13"]),
        Bordered(parts: ["4111 1111 1111 1111", "5555 5555 5555 4444"], hidden: ["4111 1111 1111 1111", "5555 5555 5555 4444"]),
        Bordered(parts: ["4111111111111111", "5555555555554444"], hidden: ["4111111111111111", "5555555555554444"]),
        Bordered(parts: ["4111 1111 1111 1111", "12/28"], hidden: ["4111 1111 1111 1111"]),
        Bordered(parts: ["12/28", "4111111111111111"], hidden: ["4111111111111111"]),
        Bordered(parts: ["john@example.com", "2nd line"], hidden: ["john@example.com"]),
        Bordered(parts: ["@Alice", "hello"], hidden: ["Alice"], words: ["Alice"]),
        Bordered(parts: ["hello", "Alice", "hello"], hidden: ["Alice"], words: ["Alice"]),
    ]

    static func expectHidden(_ values: [String], in text: String, words: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let sent = try Sent(text, words: words), whole = text as NSString
        var from = 0
        for value in values {
            let place = whole.range(of: value, options: .literal, range: NSRange(location: from, length: whole.length - from))
            try #require(place.location != NSNotFound, "\(value)", sourceLocation: sourceLocation)
            from = NSMaxRange(place)
            let hidden = (place.location..<from).allSatisfy { sent.isHidden.indices.contains($0) && sent.isHidden[$0] }
            #expect(hidden, "\(text.debugDescription) went out as \(sent.text.debugDescription)", sourceLocation: sourceLocation)
        }
        #expect(Array(sent.redaction.restore(sent.text).unicodeScalars) == Array(text.unicodeScalars), "\(sent.text.debugDescription)", sourceLocation: sourceLocation)
    }

    @Test(arguments: bordered, borders)
    func aValueWithOnlyAnInvisibleBorderIsHidden(_ bordered: Bordered, _ border: String) throws {
        let text = bordered.parts.joined(separator: border)
        try Self.expectHidden(bordered.hidden, in: text, words: bordered.words)
        try Self.expectHidden(bordered.hidden, in: "note: " + text + " and more", words: bordered.words)
    }

    @Test func aNumberBetweenTwoDirectionMarksIsHidden() throws {
        for (open, close) in [("\u{202D}", "\u{202C}"), ("\u{202A}", "\u{202C}"), ("\u{2068}", "\u{2069}"), ("\u{200E}", "\u{200E}")] {
            for number in ["13812345678", "+14155552671", "4111111111111111"] {
                try Self.expectHidden([number], in: "mobile" + open + number + close, words: [])
                try Self.expectHidden([number], in: "mobile" + open + number + close + "ok", words: [])
            }
        }
    }

    struct Spelling: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let with: String
        let without: String
    }

    static let spellings = [
        Spelling(testDescription: "a Persian name", with: "\u{639}\u{644}\u{6CC}\u{200C}\u{631}\u{636}\u{627}", without: "\u{639}\u{644}\u{6CC}\u{631}\u{636}\u{627}"),
        Spelling(testDescription: "渡辺", with: "渡辺\u{E0100}", without: "渡辺"),
        Spelling(testDescription: "Project ❤️", with: "Project \u{2764}\u{FE0F}", without: "Project \u{2764}"),
        Spelling(testDescription: "Donauschiff", with: "Donau\u{AD}schiff", without: "Donauschiff"),
        Spelling(testDescription: "a woman and a computer", with: "\u{1F469}\u{200D}\u{1F4BB}", without: "\u{1F469}\u{1F4BB}"),
        Spelling(testDescription: "a family", with: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", without: "\u{1F468}\u{1F469}\u{1F467}"),
    ]

    @Test(arguments: spellings, [true, false])
    func aWordIsHiddenWithAndWithoutItsInvisibleCharacter(_ spelling: Spelling, _ wordHasIt: Bool) throws {
        let word = wordHasIt ? spelling.with : spelling.without
        for written in [spelling.with, spelling.without] {
            for (before, after) in [("", ""), ("I met ", " today"), ("（", "）"), ("line\n", "\nline")] {
                let text = before + written + after, sent = try Sent(text, words: [word])
                #expect(sent.text == before + "[ITEM_1]" + after, "\(text.debugDescription)")
                #expect(Array(sent.redaction.restore(sent.text).unicodeScalars) == Array(text.unicodeScalars), "\(sent.text.debugDescription)")
            }
        }
    }
}
