import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Maintainer decisions a, b and c of the click round (the magic key in a Microsoft Teams box emptied with ⌫, 0.7.9). Acceptance
// tests written by an author other than the fix's (AGENTS.md rule 11). Reproductions and their near controls; the controls
// for hosts that tell the truth are in TeamsAtClickControlsAcceptanceTests.
//
// On screen (2026-12-18, Teams in pinyin input): "ceshi ␣ (测试), ⌫ until the box is empty, switch to another app, CLICK the Teams
// box with the mouse, @": the list does not open, "@" goes into the box. With ⌘Tab instead of the click the list opens (the
// `.blur` parks the record, `.focus` brings it back). The field read at the activation after the ⌫ still tells the deleted
// characters ("2 + 0 characters"), later none. The click sends `.pointerDown`, which forgets the whole record (what ⌫ took out
// too) and marks the caret moved, so the stale text is believed.
//
// Decision a: in a stale-after-backspace host a mouse click must not make the core believe text its own record says ⌫ took out:
// after the click the magic key in the emptied box opens the list, the first press.
// Decision b: narrow: a click into REAL text still goes by the field ("hi" typed and picked as English, away, click back after
// it, @: "hi@", no list); a field that reports nothing opens the list; text of its own before the deleted run: the key's own
// character after it, no list, as ⌘Tab does.
// Decision c: the same for a box emptied by several pinyin picks + ⌫, by a ⌃V clipboard-history row + ⌫, and a fresh box
// never typed in (the field reports nothing, or the placeholder "Type a message\n" with the caret at 0): the list opens.
//
// How the rig models the click (both orders the Mac can make), `Order`:
//   - `pointerFirst`: the click lands while the OTHER app is still focused (`.pointerDown` / the button, then `.blur`, Teams'
//     field `.focus`); the activation read is the stale one.
//   - `focusFirst`: Teams' field is focused first (the switch of TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack),
//     then the click inside its web content: `.pointerDown` after `.focus` (the owner's "read without activation").
// `Click.event` is `rig.clickInTheField()` (`.pointerDown` and the button), `Click.system` only `rig.world.button()` (the
// session hears of it by `buttonUsedWithin`, as `caretMayHaveMoved`).
//
// Assumptions where the spec leaves room:
//   - The field the box tells when it comes back is what the stale document says (the deleted text), as at the Mac's activation;
//     `Shows.stale` and `Shows.lagging`, both ways of reading (`Backspace.reads`). The stand-in engine knows "nihao" (你好),
//     "hao" (好), not "ceshi": "nihao ␣ ⌫ ⌫" stands for "ceshi ␣ ⌫ ⌫".
//   - No wall-clock gap: the key comes right after the click, and "shortly after" is therefore always true.
//   - A field that reports the deleted text AND a caret in the middle of it is not modelled (the rig puts the caret at the end).
//   - The text-of-its-own case: whatever ⌘Tab (`switchAndBack`) does today in a Teams box with "ab" before the run, the click
//     does the same (`theClickDoesWhatTheSwitchDoes`), and the outcome is also asserted: the key's own character, no list.
@Suite(.serialized)
struct TeamsAtClickReturnAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    enum Order: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case pointerFirst, focusFirst
        var testDescription: String { rawValue }
    }

    enum Click: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case event, system
        var testDescription: String { rawValue }
    }

    /// One way back for one kind of field: how it is read, how it lags, the order and the kind of click.
    struct Way: Sendable, CustomTestStringConvertible {
        let field: Magic.Field
        let shows: Shows
        let order: Order
        let click: Click
        var testDescription: String { "\(field), \(shows), \(order), \(click)" }
        static let all: [Way] = Backspace.reads.flatMap { field in
            Shows.behind.flatMap { shows in
                Order.allCases.flatMap { order in Click.allCases.map { Way(field: field, shows: shows, order: order, click: $0) } }
            }
        }
    }

    static let placeholder = "Type a message\n"

    /// The focus leaves for another app and comes back to Teams' field, which tells `returning` (its caret `caret`, nil: at
    /// the end); the mouse button is used as `order` and `click` say.
    static func comeBackByClick(_ typist: Typist, returning: String, caret: Int? = nil, order: Order, click: Click) {
        let host = typist.host
        let app = host.app
        func press() {
            if click == .event { typist.rig.clickInTheField() } else { typist.rig.world.button() }
        }
        host.send(.blur)
        host.app = "com.example.other"
        host.document = "other app's text"
        host.caretOffset = nil
        host.focus()
        if order == .pointerFirst { press() }
        host.send(.blur)
        host.app = app
        host.document = returning
        host.caretOffset = caret
        host.focus()
        if order == .focusFirst { press() }
    }

    /// The same without the mouse: ⌘Tab away and back.
    static func comeBackBySwitch(_ typist: Typist, returning: String, caret: Int? = nil) {
        TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: returning)
        typist.host.caretOffset = caret
    }

    /// `steps` played in a fresh Teams-model box, the click back with what the stale box tells, the magic key.
    static func clicked(_ field: Magic.Field, _ shows: Shows, _ steps: [String], trigger: String, input: Language,
                        order: Order, click: Click, there: String = "") throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input, there: there)
        TeamsAt.play(steps, in: typist)
        comeBackByClick(typist, returning: typist.host.document, order: order, click: click)
        try Magic.check(typist.rig, types: input)
        typist.magicKey()
        return typist
    }

    // MARK: - Decision a: pinyin and English, the box ⌫ed empty

    /// "nihao ␣ ⌫ ⌫ [click back] @": the box is empty, the list opens, the first press. (Space and the digit 1 pick.)
    @Test(arguments: Way.all)
    func pinyinThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for (name, _) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let steps = ["nihao", name == "1" ? "1" : "␣", "⌫", "⌫"]
                let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .chinese, order: order, click: click)
                #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
            }
        }
    }

    /// "hello ⌫×5 [click back] @", English typed: the list opens.
    @Test(arguments: Way.all)
    func englishThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let steps = ["hello", "⌫", "⌫", "⌫", "⌫", "⌫"]
            let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .english, order: order, click: click)
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
        }
    }

    // MARK: - Decision c: several picks, a clipboard row, a fresh box

    /// "nihao ␣ hao ␣" (你好好) ⌫×3 [click back] @: several picks, all taken out: the list opens.
    @Test(arguments: Way.all)
    func severalPicksThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let steps = ["nihao", "␣", "hao", "␣", "⌫", "⌫", "⌫"]
            let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .chinese, order: order, click: click)
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
        }
    }

    /// ⌃V ⏎ (the clipboard row "cd" put in an empty box) ⌫ ⌫ [click back] @: the list opens.
    @Test(arguments: Way.all)
    func aClipboardRowThenClickBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let host = typist.host
            host.send(.passwordField(false, focus: host.session.fieldSession))
            host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
            host.clipboard = .text("cd")
            host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
            host.keepClipboardHistory()
            typist.rig.press(FakeHost.controlV)
            try #require(host.panel?.rows.first?.text == "cd", "\(field), \(shows): \(typist.state)")
            typist.rig.press(FakeHost.enter)
            try #require(host.document == "cd", "\(field), \(shows): \(typist.state)")
            TeamsAt.backspace(2, in: typist)
            Self.comeBackByClick(typist, returning: host.document, order: order, click: click)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): ⌃V ⏎ ⌫ ⌫ [click back] \(trigger): \(typist.state)")
        }
    }

    /// A box never typed in, the field reports nothing or the placeholder with the caret at 0: after the click back the
    /// list opens (passes today; guards the fix against believing the placeholder).
    @Test(arguments: Way.all)
    func aFreshBoxClickedBackTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for told in ["", Self.placeholder] {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                Self.comeBackByClick(typist, returning: told, caret: told.isEmpty ? nil : 0, order: order, click: click)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): fresh box tells \(String(reflecting: told)) [click back] \(trigger): \(typist.state)")
            }
        }
    }

    /// The emptied box that the field now reports as the placeholder with the caret at 0 (the AX view of the Mac): the list
    /// opens after the click back (passes today; guards the fix).
    @Test(arguments: Way.all)
    func anEmptiedBoxTellingThePlaceholderTheListOpens(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
            TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
            Self.comeBackByClick(typist, returning: Self.placeholder, caret: 0, order: order, click: click)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows), \(order), \(click): nihao ␣ ⌫ ⌫ [click back, placeholder] \(trigger): \(typist.state)")
        }
    }

    // MARK: - Decision b: real text stays with the field

    /// "hi" typed and picked as English with 1, away, click back after it, @: "hi@", no list (passes today; must keep passing).
    @Test(arguments: Way.all)
    func realTextBeforeTheCaretTheKeyIsItsOwn(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
            TeamsAt.play(["hi", "1"], in: typist)
            try #require(typist.host.document == "hi", "\(field), \(shows): \(typist.state)")
            Self.comeBackByClick(typist, returning: "hi", order: order, click: click)
            typist.magicKey()
            let own = Magic.character(trigger, in: .chinese)
            #expect(typist.host.document == "hi" + own && TeamsAt.typedItsOwn(typist, trigger, .chinese),
                    "\(field), \(shows), \(order), \(click): hi 1 [click back] \(trigger): \(typist.state)")
        }
    }

    /// Text of its own before the deleted run ("ab" there, "nihao ␣ ⌫ ⌫"): the key's own character, no list, after the
    /// click as after ⌘Tab.
    @Test(arguments: Way.all)
    func textOfItsOwnBeforeTheDeletedRunTheKeyIsItsOwn(way: Way) throws {
        let (field, shows, order, click) = (way.field, way.shows, way.order, way.click)
        for trigger in Magic.allTriggers {
            let steps = ["nihao", "␣", "⌫", "⌫"]
            let typist = try Self.clicked(field, shows, steps, trigger: trigger, input: .chinese, order: order, click: click, there: "ab")
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows), \(order), \(click): ab there, \(TeamsAt.said(steps, trigger)) [click back]: \(typist.state)")
        }
    }

    /// The reference: the same by ⌘Tab (the switch): what the click must match.
    @Test(arguments: Backspace.reads, Shows.behind)
    func theClickDoesWhatTheSwitchDoes(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "ab")
            TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
            Self.comeBackBySwitch(typist, returning: typist.host.document)
            try Magic.check(typist.rig, types: .chinese)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): ab there, nihao ␣ ⌫ ⌫ [⌘Tab] \(trigger): \(typist.state)")
        }
    }
}
