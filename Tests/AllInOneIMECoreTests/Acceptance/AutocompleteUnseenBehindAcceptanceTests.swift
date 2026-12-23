import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteUnseenBehindAcceptanceTests {
    static let fillers = ["\u{200B}", "\u{FEFF}", "\u{2060}"]
    static let draft = "See you tomorrow"

    static func behindTheText(_ filler: String) -> String { "\(filler)\n\(filler)\n\(filler)" }

    static func context(_ after: String) -> Autocomplete.Context? {
        Autocomplete.context(FieldText(before: draft, after: after))
    }

    static func named(_ text: String) -> String { text.debugDescription }

    @Test(arguments: fillers)
    func unseenCharactersBehindTheTextAreNoText(_ filler: String) {
        let ends = [Self.behindTheText(filler), filler, "\(filler)\(filler)", "\(filler)\n", "\n\(filler)", " \(filler) ",
                    "\r\n\(filler)", "\(filler)\n\n\(filler)"]
        for end in ends { #expect(Self.context(end) == Autocomplete.Context(before: Self.draft), "\(Self.named(end))") }
    }

    @Test func theyCountTheSameTogether() {
        let end = Self.fillers.joined() + "\n" + Self.fillers.reversed().joined(separator: "\n")
        #expect(Self.context(end) == Autocomplete.Context(before: Self.draft))
    }

    @Test(arguments: fillers)
    func theNextLineGoesWithoutThem(_ filler: String) {
        let end = "\(filler)\n\(filler)Best \(filler)regards,\(filler)\n\(filler)"
        #expect(Self.context(end) == Autocomplete.Context(before: Self.draft, after: "\nBest regards,"))
    }

    @Test(arguments: fillers)
    func beforeVisibleWordsOfTheSameLineItIsNotAsked(_ filler: String) {
        for rest in ["\(filler)at noon", "at noon\(filler)", "\(filler) \(filler)at noon\n\(filler)", ".\(filler)", "\(filler)点见"] {
            #expect(Self.context(rest) == nil, "\(Self.named(rest))")
        }
    }

    @Test func aSelectionOrAnEmptyLineIsStillNotAsked() {
        let text = FieldText(before: Self.draft, after: Self.behindTheText("\u{200B}"))
        #expect(Autocomplete.context(text, selection: 2..<5) == nil)
        #expect(Autocomplete.context(text, selection: 16..<16) == Autocomplete.Context(before: Self.draft))
        #expect(Autocomplete.context(FieldText(before: Self.draft + "\n", after: Self.behindTheText("\u{200B}"))) == nil)
    }

    static let apps = ["com.electron.lark", ESRig.chatApp]

    static func rig(_ rest: String, app: String) -> ESRig {
        let rig = ESRig(answer: " at noon.", autocomplete: true, app: app)
        rig.host.document = String(draft.dropLast()) + rest
        rig.host.caretOffset = draft.count - 1
        rig.wait(0.2)
        rig.host.type(String(draft.suffix(1)))
        rig.pauseEnds()
        return rig
    }

    @Test(arguments: fillers, apps)
    func atTheEndOfTheTextItIsAskedWithoutThem(_ filler: String, _ app: String) async throws {
        try await withInterfaceLanguage("en") {
            let end = Self.behindTheText(filler), rig = Self.rig(end, app: app)
            let bodies = try rig.providerRequests.map { try JSONSerialization.jsonObject(with: Data(RedactionTests.body($0).utf8)) }
            let asked = bodies.flatMap(AutocompleteFormRequestAcceptanceTests.texts).filter { $0.contains(Self.draft) }
            #expect(asked == ["<before>\(Self.draft)</before>"] && rig.host.ghost == " at noon.", "\(asked.map(Self.named))")
            rig.clock.advance(0.5)
            #expect(rig.host.press(FakeHost.tab))
            #expect(rig.host.document == Self.draft + " at noon." + end)
        }
    }

    @Test(arguments: fillers)
    func beforeVisibleWordsNothingGoes(_ filler: String) async {
        await withInterfaceLanguage("en") {
            let rig = Self.rig("\(filler) and Friday\(Self.behindTheText(filler))", app: "com.electron.lark")
            #expect(rig.providerRequests.isEmpty && rig.host.ghost == nil)
        }
    }

    static func beginBefore(_ rest: String, in host: FakeHost) {
        (host.document, host.caretOffset) = (rest, 0)
        host.focus()
    }

    @Test(arguments: fillers)
    func theInlineAnswerComesWithThemBehindTheCaret(_ filler: String) async {
        let end = Self.behindTheText(filler)
        let cases: [(String, String?)] = [(end, "8"), ("\(filler) and more\(end)", nil)]
        for (rest, shown) in cases { #expect(InlineAnswer079.answer("3+5=", after: rest)?.text == shown, "\(Self.named(rest))") }
        await withInterfaceLanguage("en") {
            for (rest, shown) in cases {
                let r = InlineAnswer079Session.rig(app: "com.electron.lark")
                Self.beginBefore(rest, in: r.host)
                r.host.type("3+5=")
                #expect(r.host.ghost == shown, "\(Self.named(rest))")
                r.clock.advance(0.5)
                #expect(r.host.press(FakeHost.tab) == (shown != nil), "\(Self.named(rest))")
                #expect(r.host.document == "3+5=" + (shown ?? "") + rest)
            }
        }
    }

    @Test(arguments: fillers)
    func thePromiseReminderComesWithThemBehindTheCaret(_ filler: String) async {
        let (end, promise) = (Self.behindTheText(filler), PromiseReminder079Session.promise)
        #expect(PromiseReminder079.offer(promise, after: end) != nil)
        #expect(PromiseReminder079.offer(promise, after: end) == PromiseReminder079.offer(promise))
        PromiseReminder079.nothing(promise, after: "\(filler) and more\(end)")
        await withInterfaceLanguage("en") {
            let r = PromiseReminder079Session.rig(app: "com.electron.lark")
            Self.beginBefore(end, in: r.host)
            r.offered(promise)
            r.takes()
            let other = PromiseReminder079Session.rig(app: "com.electron.lark")
            Self.beginBefore("\(filler) and more\(end)", in: other.host)
            other.offered(promise)
            other.tabIsTheApps("visible words behind the caret")
        }
    }
}
