import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The shared rig of the TeamsAt* acceptance tests (the magic key in a Microsoft Teams box emptied with ⌫, 0.7.9): small
// helpers over WebViewApps079BackspaceAcceptanceTests' `Typist` (a field that tells its text, behind the ⌫ or not) and
// MagicKeyAtStartAcceptanceTests' `Rig`. No product code, no new seam.
//
// Words of the stand-in engine (`TriggerPunctuationAcceptanceTests.RimeIcePunctuationEngine`): nihao 你好 拟好, hao 好 号,
// xiexie 谢谢 写写; any other letters are a word it doesn't know ("hello"), put in as typed with Space or 1.
enum TeamsAt {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Typist = Backspace.Typist
    typealias Shows = Backspace.Shows

    /// The keys that pick pinyin's first row: Space, and the digit 1.
    static let picks: [(name: String, key: KeyEvent)] = [("␣", FakeHost.space), ("1", k("1"))]

    /// A field that tells its text as `shows` says, read as `field` says, typing in `input`, `trigger` the magic key,
    /// `there` already in it (text of its own the input method never saw: the shell is told the field is no password
    /// field then, so the read of what is before a run may be made, as on the Mac).
    static func typist(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language, there: String = "",
                       sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        if shows != .truthful { markStale(typist) }
        try Magic.check(typist.rig, types: input, sourceLocation: sourceLocation)
        if !there.isEmpty {
            typist.host.send(.passwordField(false, focus: typist.host.session.fieldSession))
            typist.host.document = there
        }
        return typist
    }

    /// The Teams model (`stale`, `lagging`) is an app the shell knows keeps telling the character a ⌫ took out
    /// (`SessionServices.staleAfterBackspace`, coordinator decision 0 of round 3: yes for a web view host, no for every
    /// other app). Truthful and silent models leave it at its default, false. Call again after changing `host.app`.
    static func markStale(_ typist: Typist) {
        let app = typist.host.app
        typist.host.session.services.staleAfterBackspace = { $0 == app }
    }

    /// The field takes the focus (again): a stale host asks the shell how many characters are before the caret
    /// (`SessionOutput.readCaretOffset`), answered by `FakeHost.accessibilityCaretOffset` before the next key. Call after
    /// `markStale` (`typist`) and after the field's text is told (`there`).
    static func takeFocus(_ typist: Typist) {
        typist.host.focus()
    }

    /// ⌫ alone, `count` times, which the session lets through to the app.
    static func backspace(_ count: Int, in typist: Typist) {
        for _ in 0..<count { typist.backspace() }
    }

    /// One step of a sequence: "⌫" ⌫ alone, "␣" Space, "↓" "↑" "⇥" "⎋" "⏎" those keys, anything else typed key by key.
    static func play(_ steps: [String], in typist: Typist) {
        for step in steps {
            switch step {
            case "⌫": typist.backspace()
            case "↓": typist.rig.press(FakeHost.down)
            case "↑": typist.rig.press(FakeHost.up)
            case "⇥": typist.rig.press(FakeHost.tab)
            case "⎋": typist.rig.press(FakeHost.escape)
            case "⏎": typist.rig.press(FakeHost.enter)
            case "␣": typist.type(" ")
            default: typist.type(step)
            }
        }
    }

    /// The key's own character after what is before the caret: no list, nothing pending, the field's text ending with
    /// what `trigger` types in `input`.
    static func typedItsOwn(_ typist: Typist, _ trigger: String, _ input: Language) -> Bool {
        typist.typedItsOwn(Magic.character(trigger, in: input))
    }

    /// `keys`, as written in a failure message.
    static func said(_ steps: [String], _ trigger: String) -> String { (steps + [trigger]).joined(separator: " ") }
}
