import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteFormAnswerAcceptanceTests {
    typealias Form = AutocompleteForm

    static let sizes = [1, 4, 11, 1000]

    static func shown(_ answer: String, before: String = AutocompleteForm.before) -> String? {
        Autocomplete.trimmed(answer, before: before)
    }

    static let thoughts = [
        "The user asks about a deadline. A weekday fits here. ",
        "The text stops after \"to\".\n\nA day is the most likely word.\n",
        "Let me think about what could come here: a date, a weekday or a month would all fit it ",
        "用户在商量截止日期，后面最可能是一个日期或者星期几，所以我选一个比较常见的说法：",
        "<reasoning>The user wants a later day.</reasoning>\n",
        "Here it is:\n",
    ]

    @Test(arguments: thoughts)
    func whatStandsBeforeTheFirstMarkIsNotShown(_ thought: String) async throws {
        #expect(Self.shown(thought + Form.marked(Form.words)) == Form.words)
        for size in Self.sizes {
            let pieces = Form.pieces(of: thought + Form.marked(Form.words), size)
            #expect(try await Form.offered(pieces) == Form.words, "in pieces of \(size)")
        }
    }

    static let remarks = [
        " That is a weekday.", "\n\nI chose a weekday because of the word deadline.", "\n<reasoning>A day fits.</reasoning>",
        " tomorrow", "\n" + AutocompleteForm.marked(" next month"),
    ]

    @Test(arguments: remarks)
    func whatStandsBehindTheClosingMarkIsNotShown(_ remark: String) async throws {
        #expect(Self.shown(Form.marked(Form.words) + remark) == Form.words)
        for size in Self.sizes {
            let pieces = Form.pieces(of: Form.marked(Form.words) + remark, size)
            #expect(try await Form.offered(pieces) == Form.words, "in pieces of \(size)")
        }
    }

    @Test func betweenTheMarksItIsReadAsBefore() {
        #expect(Self.shown(Form.marked("\n next Wednesday?\n")) == Form.sentence)
        #expect(Self.shown(Form.marked(" next Wednesday? I can bring the slides.")) == Form.sentence)
        #expect(Self.shown("```\n" + Form.marked(Form.sentence) + "\n```") == Form.sentence)
        #expect(Self.shown("用户在约朋友吃饭。" + Form.marked("一起去吃火锅吧？") + "这样接比较自然。", before: "这周五晚上我们") == "一起去吃火锅吧？")
    }

    static let empty = [
        AutocompleteForm.marked(""), AutocompleteForm.marked(" "), AutocompleteForm.marked("\n"),
        "The amount is missing.\n" + AutocompleteForm.marked(""),
        AutocompleteForm.marked("") + "\nThe amount is missing.",
        AutocompleteForm.marked("") + " next Wednesday?",
        "<reasoning>No amount is given.</reasoning>" + AutocompleteForm.marked("") + "\n\nTell me the amount.",
    ]

    @Test(arguments: empty)
    func anEmptyPairOffersNothing(_ answer: String) async throws {
        #expect(Self.shown(answer) == nil)
        for size in Self.sizes { #expect(try await Form.offered(Form.pieces(of: answer, size)) == nil, "in pieces of \(size)") }
    }

    static func isPieceOfTheWords(_ shown: String?) -> Bool { shown.map { Form.words.hasPrefix($0) } ?? true }

    @Test func anAnswerCutInTheMiddleOfAMarkShowsNoPieceOfIt() async throws {
        for count in 1..<Form.opening.count {
            #expect(Self.shown(String(Form.opening.prefix(count))) == nil, "\(count) characters of the first mark")
        }
        for count in 1..<Form.closing.count {
            let answer = Form.opening + Form.words + Form.closing.prefix(count)
            #expect(Self.shown(answer) == Form.words, "\(count) characters of the closing mark")
            #expect(try await Form.offered([answer], stop: "max_tokens") == Form.words, "\(count) characters of the closing mark")
        }
        for count in 0...Form.words.count {
            #expect(Self.isPieceOfTheWords(Self.shown(Form.opening + Form.words.prefix(count))), "\(count) characters of the words")
        }
    }

    @Test func aThoughtBeforeAFirstMarkCutInTheMiddleIsNotShown() async throws {
        for count in 2..<Form.opening.count {
            let answer = "A day fits here. " + Form.opening.prefix(count)
            #expect(Self.shown(answer) == nil, "\(count) characters of the first mark")
            #expect(try await Form.offered([answer], stop: "max_tokens") == nil, "\(count) characters of the first mark")
        }
    }

    @Test(arguments: remarks.filter { !$0.contains(AutocompleteForm.opening) })
    func behindAClosingMarkWithoutAFirstOneNothingIsShownEither(_ remark: String) async throws {
        let answer = Form.words + Form.closing + remark
        #expect(Self.shown(answer) == Form.words)
        for size in Self.sizes { #expect(try await Form.offered(Form.pieces(of: answer, size)) == Form.words, "in pieces of \(size)") }
    }

    @Test func aLessThanSignInPlainWordsStays() {
        #expect(Self.shown(" is a <") == " is a <")
        #expect(Self.shown(Form.marked(" is a < b")) == " is a < b")
    }

    static let ways = [
        [AutocompleteForm.opening, AutocompleteForm.words, AutocompleteForm.closing],
        ["<contin", "uation> next Wed", "nesday</contin", "uation>"],
        ["Let me see. A day fits.\n", AutocompleteForm.marked(AutocompleteForm.words)],
    ]

    @Test(arguments: ways)
    func theReadingEndsAtTheClosingMark(_ pieces: [String]) async throws {
        #expect(try await Form.offered(pieces, stop: "refusal") == Form.words)
    }

    @Test func theReadingEndsAtTheClosingMarkOfAnEmptyPairToo() async throws {
        #expect(try await Form.offered([Form.opening, Form.closing], stop: "refusal") == nil)
        #expect(try await Form.offered(["The amount is missing. ", Form.marked("")], stop: "refusal") == nil)
    }

    @Test func aWholeSentenceBehindTheFirstMarkEndsTheReadingAsBefore() async throws {
        #expect(try await Form.offered([Form.opening, Form.sentence], stop: "refusal") == Form.sentence)
    }

    @Test func plainWordsAreOfferedAsBefore() async throws {
        #expect(Self.shown("<after>day.</after>", before: "by the end of the ") == "day.")
        #expect(Self.shown("<after>file?</after>", before: "Can you send me the") == " file?")
        #expect(Self.shown(Form.sentence) == Form.sentence)
        for size in Self.sizes {
            let (two, tagged) = (Form.sentence + " I can bring the slides.", "<after>" + Form.words + "</after>")
            #expect(try await Form.offered(Form.pieces(of: two, size)) == Form.sentence, "in pieces of \(size)")
            #expect(try await Form.offered(Form.pieces(of: tagged, size)) == Form.words, "in pieces of \(size)")
        }
    }

    static let ownTags = [
        "<reasoning>The user wants a later day.</reasoning>", "<reasoning>The user wants a later day.", "<me> next Wednesday?</me>",
        "<answer> next Wednesday?</answer>", "<think>\nA day fits.\n</think>\n next Wednesday?", "\n <thinking>A day fits.",
        "<output> next Wednesday",
    ]

    @Test(arguments: ownTags)
    func anAnswerThatStartsWithATagOfItsOwnOffersNothing(_ answer: String) async throws {
        #expect(Self.shown(answer) == nil)
        for size in Self.sizes { #expect(try await Form.offered(Form.pieces(of: answer, size)) == nil, "in pieces of \(size)") }
    }

    @Test func aTagGoesOnWithATextThatHasTagsItself() async throws {
        let list = "<ul>\n<li>Milk</li>\n", item = "<li>Bread</li>"
        #expect(Self.shown(item, before: list) == item)
        #expect(try await Form.offered(Form.pieces(of: item, 4), before: list) == item)
        #expect(Self.shown(Form.marked(item), before: list) == item)
    }

    @Test func aLessThanSignThatOpensNoTagIsPartOfTheWords() {
        #expect(Self.shown("<3 See you there!", before: "Thanks so much ") == "<3 See you there!")
    }

    @Test func inAFieldOnlyTheWordsShowAndTabPutsOnlyThemIn() async {
        await withInterfaceLanguage("en") {
            for answer in [Form.marked(Form.sentence), "A day fits. " + Form.marked(Form.sentence) + " That is a weekday."] {
                let rig = ESRig(answer: answer, autocomplete: true, app: "com.apple.mail")
                rig.host.document = String(Form.before.dropLast())
                rig.wait(0.2)
                rig.host.type(String(Form.before.suffix(1)))
                rig.pauseEnds()
                #expect(rig.host.ghost == Form.sentence && rig.host.document == Form.before)
                rig.clock.advance(0.5)
                #expect(rig.host.press(FakeHost.tab))
                #expect(rig.host.document == Form.before + Form.sentence && rig.providerRequests.count == 1)
            }
        }
    }

    @Test(arguments: [AutocompleteForm.marked(""), "The amount is missing. " + AutocompleteForm.marked(""), "<reasoning>The user pays."])
    func inAFieldAnEmptyPairIsAsAnEmptyAnswer(_ answer: String) async {
        await withInterfaceLanguage("en") {
            let walk = AutocompleteFormWalk(answer: answer, before: "The total comes to ", next: "a")
            #expect(walk.looks.allSatisfy { $0.ghost == nil && !$0.kept } && walk.looks.map(\.requests) == [0, 1, 1, 2, 2], "\(walk)")
            #expect(walk == AutocompleteFormWalk(answer: "", before: "The total comes to ", next: "a"))
        }
    }
}
