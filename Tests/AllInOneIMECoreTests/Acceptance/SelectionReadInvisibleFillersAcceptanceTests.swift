import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SelectionReadInvisibleFillersAcceptanceTests {
    typealias Slack = SelectionReadSlacksEmptyBoxAcceptanceTests
    typealias Window = SelectionReadWindowsRowAcceptanceTests
    typealias Box = Slack.Box
    typealias Place = Slack.Place
    typealias Telling = Slack.Telling
    typealias Way = SelectionReadBlanksToldWithTheKeyAcceptanceTests.Way

    struct Selected: Sendable, CustomTestStringConvertible {
        let before: String, text: String, after: String

        init(_ before: String, _ text: String, _ after: String) { (self.before, self.text, self.after) = (before, text, after) }

        var place: Place {
            let start = (before as NSString).length
            return Place(document: before + text + after, selection: start..<start + (text as NSString).length)
        }

        var testDescription: String { SelectionReadInvisibleFillersAcceptanceTests.codes(place.document) + " \(place.selection)" }
    }

    static let invisible = ["\u{FEFF}", "\u{2060}", "\u{200B}"]
    static let blanks = [" ", "\n", "\t", "\r\n", "\u{A0}", "\u{3000}"]
    static let visible = ["a", "字", "7", ".", "👍", "\u{FFFC}"]

    static let fillers = invisible.map { Selected("", $0, "") } + [
        Selected("", "\u{FEFF}\n", ""), Selected("", "\n\u{2060}", ""), Selected("one", "\u{FEFF} \u{2060}", "two"),
        Selected("Hi", " \u{200B}\r\n\u{FEFF}", "Bob"), Selected("Hi\n", "\u{2060}\u{FEFF}\u{200B}", "\nBob"),
    ]
    static let texts = [
        Selected("", "\u{FEFF}a", ""), Selected("one", "\u{FEFF}b\u{2060}", "two"), Selected("Hi ", "\u{200B}\n\u{FEFF}字 \u{2060}", "Bob"),
    ]

    static func codes(_ text: String) -> String {
        text.unicodeScalars.map { $0.isASCII && $0.value > 0x20 ? String($0) : "<" + String($0.value, radix: 16, uppercase: true) + ">" }.joined()
    }

    static func mixes(ofUpTo length: Int) -> [String] {
        var all: [String] = [], longest = [""]
        for _ in 0..<length {
            longest = longest.flatMap { mix in (invisible + blanks).map { mix + $0 } }
            all += longest
        }
        return all
    }

    @Test func anyMixOfFillersAndBlanksIsNothingSelected() {
        let mixes = Self.mixes(ofUpTo: 4)
        let taken = mixes.filter { !Composer.Selection.isNone($0) }
        #expect(taken.isEmpty, "\(taken.count) of \(mixes.count) count as a text: \(taken.prefix(8).map(Self.codes))")
    }

    @Test(arguments: visible)
    func oneVisibleCharacterAmongThemMakesItASelection(character: String) {
        var passedOver: [String] = [], count = 0
        for mix in Self.mixes(ofUpTo: 2) {
            for at in 0...mix.count {
                let text = String(mix.prefix(at)) + character + String(mix.dropFirst(at))
                count += 1
                if Composer.Selection.isNone(text) { passedOver.append(text) }
            }
        }
        #expect(passedOver.isEmpty, "\(passedOver.count) of \(count) count as nothing: \(passedOver.prefix(8).map(Self.codes))")
    }

    static func box(_ selected: Selected, _ telling: Telling, typing text: String) -> Box {
        let box = Box(selected.place, telling: telling)
        for character in text { box.press(character == " " ? FakeHost.space : k(String(character))) }
        box.host.answerFieldReads()
        #expect(!box.host.composer.selectionPending, "told \(telling): the read goes on: \(box.shown)")
        return box
    }

    @Test(arguments: fillers, Telling.allCases)
    func theWordsTypedGoIn(selected: Selected, telling: Telling) async {
        await withInterfaceLanguage("en") {
            for way in Way.allCases {
                let box = Self.box(selected, telling, typing: "tr hello"), note = "\(way), told \(telling)"
                #expect(box.host.composer.selection == nil && !box.host.composer.draftInPanel, "\(note): taken as a selection")
                box.expectEscSays("as typed", note)
                way.go(box)
                box.expectHolds("@tr hello", opening: way.opens, note)
            }
        }
    }

    @Test(arguments: texts, [Telling.afterTheKey, .withTheKey])
    func aLetterAmongThemKeepsItASelection(selected: Selected, telling: Telling) async {
        await withInterfaceLanguage("en") {
            for way in Way.allCases {
                let box = Self.box(selected, telling, typing: "tr hello"), note = "\(way), told \(telling)"
                #expect(box.host.composer.selection == Composer.Selection(text: selected.text, range: selected.place.selection), "\(note): \(box.shown)")
                box.expectEscSays("cancel, the selection stays", note)
                way.go(box)
                box.expectUntouched(opening: way.opens, note)
            }
        }
    }

    static func field(_ selected: Selected, _ telling: Telling, typing draft: String) -> Window.Front.Field {
        let told = Window.Told(place: selected.place, text: telling == .withTheKeyAndAfterIt ? selected.text : nil)
        let field = Window.field(told, Window.Request(draft), reads: telling.readFollows)
        field.host.answerFieldReads()
        return field
    }

    static func asks(_ field: Window.Front.Field) async -> [String] {
        Window.press(field, FakeHost.enter)
        guard field.host.composer.isLevelTwo else { return [] }
        await field.settle { !field.model.requests.isEmpty }
        return field.model.requests.first.map(YourNameAcceptanceTests.texts) ?? []
    }

    @Test(arguments: ["translate hello there", "improve hello there", "brief hello there", "question hello there", "hello there"], Telling.allCases)
    func aTextCommandWorksOnTheWordsTyped(draft: String, telling: Telling) async throws {
        let usual = await Self.asks(Window.nothingSelected(Window.Request(draft)))
        try #require(usual.last?.contains("hello there") == true, "the premise: \(usual)")
        for selected in Self.fillers {
            let field = Self.field(selected, telling, typing: draft), sent = await Self.asks(field)
            #expect(sent == usual, "\(selected.testDescription): \(sent.last ?? "nothing"); with nothing selected: \(usual.last ?? "nothing")")
            #expect(field.host.document == selected.place.document, "\(selected.testDescription): \(Self.codes(field.host.document))")
        }
    }

    @Test(arguments: ["translate hello there", "improve hello there", "brief hello there", "question hello there"], [Telling.afterTheKey, .withTheKey])
    func aTextCommandWorksOnALetterAmongThem(draft: String, telling: Telling) async {
        for selected in Self.texts {
            let field = Self.field(selected, telling, typing: draft), sent = await Self.asks(field)
            #expect(sent.last?.contains(selected.text) == true, "\(selected.testDescription): \(sent.last.map(Self.codes) ?? "nothing")")
            #expect(field.host.document == selected.place.document, "\(selected.testDescription): \(Self.codes(field.host.document))")
        }
    }

    @Test(arguments: fillers, Telling.allCases)
    func everyTextCommandHasNoSelectionInUse(selected: Selected, telling: Telling) {
        let commands = Self.field(selected, telling, typing: "").host.composer.commands.filter(Composer.usesSelection)
        #expect(commands.contains(.improve) && commands.count > 3, "\(commands.map(\.name))")
        for command in commands {
            let field = Self.field(selected, telling, typing: command.name + " "), composer = field.host.composer
            #expect(composer.draftCommand == command, "\(command.name): \(composer.draft)")
            #expect(composer.selectionInUse == nil && composer.selection == nil, "\(command.name): \(Self.codes(composer.selection?.text ?? ""))")
        }
    }
}
