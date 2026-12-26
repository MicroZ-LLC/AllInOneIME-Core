import Testing
@testable import AllInOneIMECore

struct AgentBoxContentTests {
    typealias Part = AgentBoxContent.Part

    static let writings: [(String, String)] = [
        ("It timed out.", "It timed out."),
        ("one\ntwo\r\n\nthree", "one\u{2028}two\u{2028}\u{2028}three"),
        ("Done 👍🏽", "Done 👍🏽 "),
        ("好了 ❤️\n第 1️⃣", "好了 ❤️\u{2028}第 1️⃣ "),
        ("👍 done", "👍 done"),
        ("Room 12", "Room 12"),
        ("", ""),
    ]

    @Test(arguments: writings)
    func aLineBreakMakesOneParagraphAndTheCaretCanGoBehindALastEmoji(text: String, written: String) {
        #expect(AgentBoxContent.written(text) == written)
        #expect(Self.box(value: written).holds(text) || text.isEmpty)
    }

    static func box(value: String) -> AgentField {
        AgentField(app: "com.tinyspeck.slackmacgap", place: nil, text: value, inFront: true)
    }

    static let ends: [([Part], Int?)] = [
        ([.holder([.text("one")]), .holder([.text("two")]), .holder([.text("three")])], 11),
        ([.holder([.text("one")]), .holder([.text("two")]), .holder([]), .holder([.text("three")])], 12),
        ([.holder([.text("a")]), .holder([]), .holder([]), .holder([.text("b")])], 4),
        ([.holder([.text("ab")]), .holder([])], 3),
        ([.holder([.text("好的 "), .image]), .holder([.text("第二行 "), .image])], 7),
        ([.holder([.text("ok "), .image, .text(" ")])], 4),
        ([.holder([.text("see "), .holder([.text("the page")]), .text(".")])], 13),
        ([], nil),
    ]

    @Test(arguments: ends)
    func theEndCountsTextAndEmptyLinesOnly(parts: [Part], end: Int?) {
        #expect(AgentBoxContent(parts: parts).end == end)
    }

    @Test func aBoxWithOnlyAnEmojiIsNotEmpty() {
        for value in ["", "\n", "\n\n\u{FEFF}"] {
            #expect(!AgentField.isEmpty(AgentBoxContent(parts: [.holder([.image])]).told(value)), "the user's emoji would be written over")
            #expect(AgentBoxContent(parts: [.holder([])]).told(value) == value)
        }
        #expect(AgentBoxContent(parts: [.holder([.text("Hi "), .image])]).told("Hi \n") == "Hi \n")
        #expect(AgentBoxContent(parts: [.holder([.image, .image])]).told("\n\n") == "\u{FFFC}\u{FFFC}")
    }

    @Test func aBoxWhoseTextIsOnlyInItsPartsIsNotEmpty() {
        let draft = AgentBoxContent(parts: [.holder([.text("my "), .holder([.text("draft")]), .image]), .holder([])])
        for value in ["", "\n\n"] { #expect(draft.told(value) == "my draft\u{FFFC}", "the user's draft would be written over") }
        #expect(draft.told("my draft") == "my draft")
        for blank in ["", "\n", "\u{FEFF}"] { #expect(AgentBoxContent(parts: [.holder([.text(blank)])]).told("\n") == "\n") }
    }

    static let alone: [(result: String, value: String, parts: [Part])] = [
        ("👍", " ", [.holder([.image, .text(" ")])]),
        ("👍", "\n ", [.holder([.image, .text(" ")])]),
        ("👍\n🎉", "\n\n ", [.holder([.image, .text("\n"), .image, .text(" ")])]),
    ]

    @Test(arguments: alone)
    func aResultThatIsOnlyEmojiIsSeenInItsBox(result: String, value: String, parts: [Part]) {
        #expect(AgentBoxContent.written(result).hasSuffix(" ") && AgentBoxContent.showsNoWords(value))
        #expect(Self.box(value: AgentBoxContent(parts: parts).told(value)).holds(result))
    }

    @Test func aSpaceIsStillTheUsers() {
        for parts in [[], [Part.holder([.text(" ")])]] { #expect(!AgentField.isEmpty(AgentBoxContent(parts: parts).told(" "))) }
        #expect(!AgentBoxContent.showsNoWords("ok ") && AgentBoxContent.showsNoWords("") && AgentBoxContent.showsNoWords("\u{FEFF}\n"))
    }

    static let shown: [(value: String, result: String, holds: Bool)] = [
        ("好的 \n\n第二行 \n", "好的 🎉\n第二行 👍🏽", true),
        ("I \n it", "I 👍 it", true),
        ("Fixed \n\n and sent\none", "Fixed ❤️ and sent\n\none", true),
        ("\u{FFFC}", "👍", true),
        ("\u{FFFC}\u{FFFC}", "👍", false),
        ("\n", "👍", false),
        ("Room 12", "Room 13", false),
        ("I \n it", "I it too", false),
        ("Done ", "Done 👍 now", false),
        ("👎", "👍", false),
        ("Approved 👎", "Approved 👍", false),
        ("Approved 👍", "Approved 👍", true),
        ("Done 👍👎", "Done 👍", false),
        ("\u{FFFC} done 👎", "👍 done 👎", true),
        ("\u{FFFC} done 👍", "👍 done 👎", false),
        ("好了 ❤", "好了 ❤️", true),
    ]

    @Test(arguments: shown)
    func aResultWithEmojiIsSeenInItsBox(value: String, result: String, holds: Bool) {
        #expect(Self.box(value: value).holds(result) == holds)
    }
}
