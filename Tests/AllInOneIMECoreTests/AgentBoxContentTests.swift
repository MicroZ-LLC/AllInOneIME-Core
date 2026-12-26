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

    final class Element: Sendable {
        let kind: AgentBoxContent.Kind?
        let inside: [Element]?

        init(_ kind: AgentBoxContent.Kind?, _ inside: [Element]? = []) { (self.kind, self.inside) = (kind, inside) }

        static func content(_ lines: [Element]?) -> AgentBoxContent? {
            AgentBoxContent(of: Element(.holder, lines), kind: \.kind, inside: \.inside)
        }
    }

    @Test func aBoxIsReadLineByLine() {
        let lines = [Element(.holder, [Element(.text("ok ")), Element(.image)]), Element(.holder)]
        #expect(Element.content(lines) == AgentBoxContent(parts: [.holder([.text("ok "), .image]), .holder([])]))
        #expect(Element.content([]) == AgentBoxContent(parts: []))
    }

    static let halfRead: [[Element]?] = [
        nil,
        [Element(.holder), Element(.holder, nil)],
        [Element(.holder, [Element(nil)])],
        [Element(.text("ok"), nil), Element(nil)],
        (0...AgentBoxContent.mostParts).map { _ in Element(.holder) },
        [Element(.holder, (0..<AgentBoxContent.mostParts).map { _ in Element(.image) })],
    ]

    @Test(arguments: halfRead)
    func aBoxThatCouldNotBeReadWhollyIsNotTold(lines: [Element]?) {
        #expect(Element.content(lines) == nil, "a draft that wasn't read would be taken for an empty box")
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
        #expect(AgentBoxContent(parts: [.holder([.text("Hi "), .image])]).told("Hi \n") == "Hi \u{FFFC}")
        #expect(AgentBoxContent(parts: [.holder([.image, .image])]).told("\n\n") == "\u{FFFC}\u{FFFC}")
    }

    @Test func aBoxWhoseTextIsOnlyInItsPartsIsNotEmpty() {
        let draft = AgentBoxContent(parts: [.holder([.text("my "), .holder([.text("draft")]), .image]), .holder([])])
        for value in ["", "\n\n"] { #expect(draft.told(value) == "my draft\u{FFFC}\n", "the user's draft would be written over") }
        #expect(draft.told("my draft") == "my draft\u{FFFC}\n")
        for blank in ["", "\n", "\u{FEFF}"] { #expect(AgentBoxContent(parts: [.holder([.text(blank)])]).told("\n") == "\n") }
    }

    static let alone: [(result: String, value: String, parts: [Part])] = [
        ("👍", " ", [.holder([.image, .text(" ")])]),
        ("👍", "\n ", [.holder([.image, .text(" ")])]),
        ("👍\n🎉", "\n\n\n ", [.holder([.image]), .holder([.image, .text(" ")])]),
    ]

    @Test(arguments: alone)
    func aResultThatIsOnlyEmojiIsSeenInItsBox(result: String, value: String, parts: [Part]) {
        #expect(AgentBoxContent.written(result).hasSuffix(" ") && AgentBoxContent.isLeftOut(of: value))
        #expect(Self.box(value: AgentBoxContent(parts: parts).told(value)).holds(result))
    }

    @Test func aSpaceIsStillTheUsers() {
        for parts in [[], [Part.holder([.text(" ")])]] { #expect(!AgentField.isEmpty(AgentBoxContent(parts: parts).told(" "))) }
    }

    @Test(arguments: [("", true), ("\u{FEFF}\n", true), (" ", true), ("Approved \n", true), ("I \n it", true), ("ok ", false)])
    func theValueLeavesOutEmojiWhereItBreaksALine(value: String, leftOut: Bool) {
        #expect(AgentBoxContent.isLeftOut(of: value) == leftOut)
    }

    static let shown: [(value: String, parts: String, result: String, holds: Bool)] = [
        ("好的 \n\n第二行 \n", "好的 *\n第二行 *", "好的 🎉\n第二行 👍🏽", true),
        ("I \n it", "I * it", "I 👍 it", true),
        ("Fixed \n\n and sent\none", "Fixed *\n and sent\n\none", "Fixed ❤️ and sent\n\none", false),
        ("Fixed \n and sent\none", "Fixed * and sent\n\none", "Fixed ❤️ and sent\n\none", true),
        ("one\n\n\ntwo", "one\n*\ntwo", "one\n🎉\ntwo", true),
        ("good\njob", "good*job", "good👍job", true),
        ("good\njob", "good*job", "good job 👍", false),
        ("good \n\n job", "good * job", "good 👍 job", true),
        ("Yes \n\nNo", "Yes *\nNo", "Yes 👍\nNo", true),
        ("Yes\n\n No", "Yes\n* No", "Yes 👍\nNo", false),
        ("Yes\n\n No", "Yes\n* No", "Yes\n\n👍 No", true),
        ("Yes\n\n\nNo", "Yes\n*\nNo", "Yes 👍\nNo", false),
        ("Done:\n\n a\n\n b", "Done:\n* a\n* b", "Done:\n✅ a\n✅ b", true),
        ("Yes\nNo", "Yes *", "Yes\nNo", false),
        ("Approved \n", "Approved *", "Approved 👎", true),
        ("Approved 👎\n", "Approved *", "Approved 👍", false),
        ("Approved 👎\n", "Approved *", "Approved 👎", true),
        ("👍 Yes 👎\n", "* Yes *", "👍 Yes 👎", true),
        ("👍 Yes 👎\n", "* Yes *", "👎 Yes 👍", false),
        ("Yes 👎\nNo \n", "Yes 👎\nNo *", "Yes 👎\nNo 👍", true),
        ("Yes 👎\nNo \n", "Yes *\nNo *", "Yes 👍\nNo 👍", false),
        ("\n Approved", "* Approved", "Approved 👎", false),
        ("Yes \n No \n", "Yes * No *", "👍 Yes 👎 No", false),
        ("\n Yes \n No", "* Yes * No", "👍 Yes 👎 No", true),
        ("Approved", "Approved", "Approved 👎", false),
        ("Approved\n", "Approved\n", "Approved 👎", false),
        ("Approved \n", "Approved *", "Approved", false),
        ("I \n it", "I \n it", "I 👍 it", false),
        ("Done \n\n", "Done **", "Done 👍", false),
        ("• \n done\n• \n failed", "• * done\n• * failed", "- ✅ done\n- ❌ failed", true),
        ("\n done", "* done", "- ✅ done", true),
        ("Done \n", "Done *", "1. Done 👍", true),
        ("2. Done \n", "2. Done *", "1. Done 👍", false),
        ("one \n\ntwo \n", "one *\ntwo *", "1. one 👍\n2. two 👎", true),
        ("1. \n\n Done", "1. * Done", "👍 1. Done", false),
        ("• \n", "• *", "- ✅", true),
        ("▪ done", "▪ done", "- done", true),
        ("\u{FFFC}", "*", "👍", true),
        ("\n\n", "**", "👍", false),
        ("\n", "", "👍", false),
        ("Room 12", "Room 12", "Room 13", false),
        ("I \n it", "I * it", "I it too", false),
        ("Done ", "Done ", "Done 👍 now", false),
        ("👎", "👎", "👍", false),
        ("Approved 👎", "Approved 👎", "Approved 👍", false),
        ("Approved 👍", "Approved 👍", "Approved 👍", true),
        ("Done 👍👎", "Done 👍👎", "Done 👍", false),
        ("\n done 👎", "* done 👎", "👍 done 👎", true),
        ("\n done 👍", "* done 👍", "👎 done 😀", false),
        ("Pair \n", "Pair *", "Pair 👩‍💻", true),
        ("\n", "*", "👨‍👩‍👧‍👦", true),
        ("Pair \n\n", "Pair **", "Pair 👩‍💻", false),
        ("Pair 👩‍💻", "Pair 👩‍💻", "Pair 👩‍💻", true),
        ("Pair 👩", "Pair 👩", "Pair 👩‍💻", false),
        ("好了 ❤", "好了 ❤", "好了 ❤️", true),
    ]

    static func parts(_ shown: String) -> [Part] {
        shown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let texts = line.split(separator: "*", omittingEmptySubsequences: false).map { Part.text(String($0)) }
            return .holder(texts.dropFirst().reduce(into: [texts[0]]) { $0 += [.image, $1] })
        }
    }

    @Test(arguments: shown)
    func aResultWithEmojiIsSeenInItsBox(value: String, parts: String, result: String, holds: Bool) {
        let told = AgentBoxContent(parts: Self.parts(parts)).told(value)
        #expect(Self.box(value: told).holds(result) == holds, "\(told.debugDescription)")
    }
}
