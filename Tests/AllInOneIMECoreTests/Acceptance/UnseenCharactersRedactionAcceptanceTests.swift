import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite
struct UnseenCharactersRedactionAcceptanceTests {
    struct Named: Sendable, CustomTestStringConvertible {
        let name: String
        let text: String
        var testDescription: String { name }
    }

    struct Value: Sendable, CustomTestStringConvertible {
        let kind: Redaction.Kind
        let text: String
        var testDescription: String { "\(kind.rawValue) \(text)" }
    }

    static let phrase = "Blue Falcon"
    static let settings = RedactionSettings(enabled: true, customWords: [phrase])
    static let textLength = 100_000

    static let unseen: [Named] = [
        Named(name: "zero-width space", text: "\u{200B}"), Named(name: "zero-width non-joiner", text: "\u{200C}"),
        Named(name: "zero-width joiner", text: "\u{200D}"), Named(name: "word joiner", text: "\u{2060}"),
        Named(name: "byte order mark", text: "\u{FEFF}"), Named(name: "soft hyphen", text: "\u{AD}"),
        Named(name: "left-to-right mark", text: "\u{200E}"), Named(name: "right-to-left mark", text: "\u{200F}"),
        Named(name: "Arabic letter mark", text: "\u{61C}"), Named(name: "left-to-right embedding", text: "\u{202A}"),
        Named(name: "end of an embedding", text: "\u{202C}"), Named(name: "right-to-left override", text: "\u{202E}"),
        Named(name: "first strong isolate", text: "\u{2068}"), Named(name: "end of an isolate", text: "\u{2069}"),
    ]

    static let values: [Value] = [
        Value(kind: .item, text: phrase), Value(kind: .card, text: "4111 1111 1111 1111"), Value(kind: .phone, text: "138 0013 8000"),
        Value(kind: .phone, text: "+1 (555) 123-4567"), Value(kind: .email, text: "bob.smith@example.com"),
        Value(kind: .key, text: "sk-\u{70}roj-4f9Qx2LmN8pR7tV1wZ3yB6"),
    ]

    static let standsApart: [Named] = [
        Named(name: "a keycap", text: "1\u{FE0F}\u{20E3}"), Named(name: "accents of their own", text: "re\u{301}sume\u{301}"),
        Named(name: "an umlaut of its own", text: "Zu\u{308}rich"), Named(name: "two accents on a letter", text: "Vie\u{323}\u{302}t"),
    ]

    static let touches: [Named] = [
        Named(name: "a family", text: "👨‍👩‍👧‍👦"), Named(name: "a skin tone", text: "👍🏽"), Named(name: "a profession with a skin tone", text: "👩🏽‍💻"),
        Named(name: "a rainbow flag", text: "🏳️‍🌈"), Named(name: "a flag", text: "🇯🇵"), Named(name: "two flags", text: "🇺🇸🇨🇳"),
        Named(name: "a flag made of tags", text: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"),
        Named(name: "a heart shown as an emoji", text: "\u{2764}\u{FE0F}"),
        Named(name: "Korean", text: "한국어"), Named(name: "Korean in single letters", text: "\u{1112}\u{1161}\u{11AB}\u{1100}\u{116E}\u{11A8}"),
        Named(name: "old Korean", text: "\u{1112}\u{119E}\u{11AB}"), Named(name: "a Korean vowel with a filler", text: "\u{115F}\u{1161}"),
        Named(name: "Hindi", text: "नमस्ते"), Named(name: "Hindi with a joiner", text: "क्\u{200D}ष"),
        Named(name: "Sinhala with a joiner", text: "ශ්\u{200D}රී"), Named(name: "Malayalam", text: "മലയാളം"), Named(name: "Tamil", text: "தமிழ்"),
        Named(name: "Persian with a non-joiner", text: "می\u{200C}خواهم"), Named(name: "Hebrew with points", text: "שָׁלוֹם"),
    ]

    static let phrasesWithUnseen: [Named] = [
        Named(name: "a Persian name with a non-joiner", text: "علی\u{200C}رضا"), Named(name: "a Sinhala name with a joiner", text: "ශ්\u{200D}රී ලංකා"),
        Named(name: "a word and a heart", text: "Team \u{2764}\u{FE0F}"), Named(name: "a family and a word", text: "👨‍👩‍👧 Falcon"),
        Named(name: "pasted with a zero-width space", text: "Blue\u{200B} Falcon"), Named(name: "pasted with a soft hyphen", text: "Fal\u{AD}con"),
    ]

    static func shown(_ text: String) -> String {
        text.unicodeScalars.map {
            $0.properties.isDefaultIgnorableCodePoint ? "<\(String($0.value, radix: 16, uppercase: true))>" : String($0)
        }.joined()
    }

    static func same(_ first: String, _ second: String) -> Bool { Array(first.utf16) == Array(second.utf16) }

    static func spelled(_ text: String, with mark: String) -> String { text.map { String($0) }.joined(separator: mark) }

    private func expectHidden(_ written: String, as kind: Redaction.Kind = .item, before: String = "before ", after: String = " after",
                              hiding word: String = "Blue Falcon", sourceLocation: SourceLocation = #_sourceLocation) throws {
        let settings = RedactionSettings(enabled: true, customWords: [word])
        var redaction = try #require(Redaction(settings), sourceLocation: sourceLocation)
        let text = before + written + after, said = Self.shown(text)
        let found = Redaction.find(text, settings: settings)
        let whole = NSRange(location: before.utf16.count, length: written.utf16.count)
        #expect(found.map(\.range) == [whole] && found.map(\.kind) == [kind],
                "\(said): found \(found.map { "\($0.kind.rawValue) \($0.range)" }), one \(kind.rawValue) at \(whole) wanted",
                sourceLocation: sourceLocation)
        let sent = redaction.hide(text)
        #expect(Self.same(sent, before + "[\(kind.rawValue)_1]" + after), "\(said) goes out as \(Self.shown(sent))", sourceLocation: sourceLocation)
        #expect(Self.same(redaction.restore(sent), text), "\(said) comes back as \(Self.shown(redaction.restore(sent)))",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: unseen)
    func besideTheSpaceAndInsideAWordOfAPhraseItKeepsNothingFromBeingHidden(unseen: Named) throws {
        let mark = unseen.text
        for written in ["Blue\(mark) Falcon", "Blue \(mark)Falcon", "Blue\(mark) \(mark)Falcon", "Bl\(mark)ue Falcon", "Blue Fal\(mark)con",
                        "Blue\(mark)\(mark)\(mark) Falcon", "blue\(mark) FALCON", Self.spelled(Self.phrase, with: mark)] {
            try expectHidden(written)
        }
    }

    @Test(arguments: unseen, values)
    func atAnyPlaceInAValueItKeepsNothingFromBeingHidden(unseen: Named, value: Value) throws {
        for place in 1..<value.text.count {
            try expectHidden("\(value.text.prefix(place))\(unseen.text)\(value.text.dropFirst(place))", as: value.kind)
        }
        try expectHidden(Self.spelled(value.text, with: unseen.text), as: value.kind)
    }

    @Test(arguments: unseen)
    func aroundWhatIsHiddenItStaysWhereItWas(unseen: Named) throws {
        let mark = unseen.text
        for value in Self.values {
            try expectHidden(value.text, as: value.kind, before: "\(mark)be\(mark)fore\(mark) ", after: " \(mark)af\(mark)ter\(mark)")
        }
    }

    @Test func aTextWithEveryKindAndEveryUnseenCharacterComesBackUnchanged() throws {
        var redaction = try #require(Redaction(Self.settings))
        var lines: [String] = []
        for mark in Self.unseen.map(\.text) {
            for value in Self.values { lines.append("\(mark)no\(mark)te: \(Self.spelled(value.text, with: mark)) \(mark)end") }
        }
        let text = lines.joined(separator: "\n")
        let sent = redaction.hide(text)
        let seen = String(String.UnicodeScalarView(sent.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
        #expect(seen.split(separator: "\n").allSatisfy { $0.wholeMatch(of: /note: \[(ITEM|CARD|PHONE|EMAIL|KEY)_[0-9]+\] end/) != nil },
                "went out: \(Self.shown(sent))")
        #expect(Self.same(redaction.restore(sent), text), "came back: \(Self.shown(redaction.restore(sent)))")
    }

    @Test(arguments: standsApart + touches)
    func textMadeOfSeveralPartsBesideAPhraseStaysAsItIs(beside: Named) throws {
        try expectHidden(Self.phrase, before: beside.text + " ", after: " " + beside.text)
        try expectHidden(Self.phrase, before: "\(beside.text), \(beside.text) ", after: "\n\(beside.text)")
    }

    @Test(arguments: touches)
    func textMadeOfSeveralPartsRightAtAPhraseStaysAsItIs(beside: Named) throws {
        try expectHidden(Self.phrase, before: beside.text, after: beside.text)
        try expectHidden("Blue\u{200B} Falcon", before: beside.text, after: beside.text)
    }

    @Test(arguments: phrasesWithUnseen)
    func aPhraseThatHoldsAnUnseenCharacterItselfIsHidden(phrase: Named) throws {
        try expectHidden(phrase.text, hiding: phrase.text)
    }

    @Test(arguments: unseen)
    func aWordThatOnlyAnUnseenCharacterPartsFromAValueDoesNotShowIt(unseen: Named) throws {
        let mark = unseen.text, joinsTheLetterBefore = "n\(mark)".count == 1
        try expectHidden(Self.phrase, before: "see\(mark)")
        try expectHidden("138 0013 8000", as: .phone, before: "Tel\(mark)")
        if !joinsTheLetterBefore { try expectHidden(Self.phrase, after: "\(mark)and so on") }
    }

    @Test(arguments: [Named(name: "English", text: "the quick brown fox jumps over the lazy dog, "),
                      Named(name: "Chinese", text: "今天下午三点在会议室讨论新的项目计划和预算安排，"),
                      Named(name: "letters without a space", text: "letterswithoutaspace")])
    func aLongTextFullOfZeroWidthSpacesTakesLessThanASecond(words: Named) throws {
        let start = Self.phrase + " ", end = " " + Self.phrase
        let filler = Array(words.text), room = Self.textLength - start.count - end.count
        let plain = Array(start) + (0..<room).map { filler[$0 % filler.count] } + Array(end)
        var text = ""
        for (index, character) in plain.enumerated() {
            text.append(character)
            if index % 10 == 9 { text += "\u{200B}" }
        }
        try #require(plain.count == Self.textLength && text.unicodeScalars.count == Self.textLength * 11 / 10)
        var redaction = try #require(Redaction(Self.settings))
        let (sent, seconds) = Timing.cpuSeconds { redaction.hide(text) }
        #expect(seconds < 1, "\(words.name): \(Self.textLength) characters took \(seconds) s")
        #expect(sent.hasPrefix("[ITEM_1]") && sent.contains("[ITEM_2]") && !sent.contains("Fal"),
                "\(words.name): \(Self.shown(String(sent.prefix(40)))) … \(Self.shown(String(sent.suffix(40))))")
        #expect(Self.same(redaction.restore(sent), text), "\(words.name): the text came back changed")
    }
}
