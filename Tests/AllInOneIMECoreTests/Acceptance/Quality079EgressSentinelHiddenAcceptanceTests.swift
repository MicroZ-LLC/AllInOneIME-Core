import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 5 (7-G2), hidden words and API keys: with hiding on, a word the user hid and a key leave the core as placeholders
// only, on every path that sends text to an AI, in every form. The rig and the forms: Quality079EgressSentinelRig.swift.
// Each case also checks that its path ran: a word of ordinary text typed with the sentinel reached the path's sink (the
// provider, a terminal), so no case passes by sending nothing.
//
// Combinations left out, and why:
//  - XML-escaped keys: the key alphabets have no character a prompt escapes; the form is the hidden word with "&".
//  - Line breaks typed in a draft come only by pasting; the typed paths take the split forms pasted (`ESRig.enter`).
//  - Split over two fields: only autocomplete sends two segments of one field (before and after the caret) in one
//    request; every other path sends one text.
//  - The questions remembered (`SessionServices.recordQuestion`, synced through the user's own iCloud) keep the question
//    as typed: like a note, the user's own store, not an AI; not searched here (`ownStores`), reported apart.
//  - `@note` to Notion: hiding is for what goes to an AI (`RedactionSettings`: "what is hidden from the AI"); a note
//    is the user's own text to the user's own workspace. Notion is covered for password fields (the other file).

@Suite(.serialized)
struct Quality079EgressSentinelHiddenAcceptanceTests {
    /// The paths that send typed or field text to an AI, each with the forms that mean something there.
    static let typedPaths: [ESPath] = [.question, .aiCommand, .improve, .agent]
    static let fieldPaths: [ESPath] = [.reply, .selection, .autocomplete, .frontContext]

    static let cases: [ESCase] = {
        var out: [ESCase] = []
        for path in typedPaths + fieldPaths {
            for form in [ESForm.plain, .xmlEscaped, .fullWidth, .splitLines] { out.append(ESCase(path, .hiddenWord, form)) }
            for form in [ESForm.plain, .fullWidth, .splitLines] { out.append(ESCase(path, .apiKey, form)) }
        }
        out.append(ESCase(.autocomplete, .hiddenWord, .splitFields))
        out.append(ESCase(.autocomplete, .apiKey, .splitFields))
        return out
    }()

    /// A word every case types or holds beside the sentinel: it must reach the path's sink.
    static func control() -> String { "plainword" + ESSentinel.letters(5) }

    /// The user's own synced stores, which hiding doesn't cover (see the top).
    static let ownStores = ["remembered question"]

    @Test(arguments: cases)
    func sentinelLeavesAsAPlaceholderOnly(_ test: ESCase) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(test.source, test.form)
            let control = Self.control()
            let rig = ESRig(words: sentinel.words, autocomplete: test.path == .autocomplete,
                            app: test.path == .frontContext ? ESRig.editor : ESRig.chatApp)
            let reached = Self.drive(test, rig, sentinel, control)
            let sinks = rig.sinks()
            #expect(reached(sinks), "\(test.testDescription): the path didn't run (the control word reached no sink): \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "\(test.testDescription): the sentinel left: \(leaks)")
        }
    }

    /// Runs `test.path` with the sentinel planted as `test.form` says; what tells the path ran.
    static func drive(_ test: ESCase, _ rig: ESRig, _ sentinel: ESSentinel, _ control: String) -> (ESSinks) -> Bool {
        let provider: (ESSinks) -> Bool = { $0.any("HTTP \(rig.providerHost) body", holds: control) }
        switch test.path {
        case .question, .aiCommand, .improve, .agent:
            let name = ["question": "question", "aiCommand": "zebra", "improve": "improve", "agent": "agent"][test.path.rawValue]!
            rig.pick(name)
            rig.host.type(control + " ")
            rig.enter(sentinel.planted)
            rig.host.type(" ok")
            if test.path == .agent {
                rig.host.press(FakeHost.enter)
                rig.wait(0.3)
                return { $0.any("terminal", holds: control) }
            }
            rig.send()
            return provider
        case .reply:
            rig.host.document = "Alex Chen: did \(control) see \(sentinel.planted) yet?\n"
            rig.host.caretOffset = (rig.host.document as NSString).length
            rig.pick("reply")
            rig.host.type("ok")
            rig.send()
            return provider
        case .selection:
            rig.host.document = "\(control) and \(sentinel.planted) today"
            rig.host.selection = 0..<(rig.host.document as NSString).length
            rig.host.type("@improve")
            rig.host.press(FakeHost.tab)
            rig.send()
            return provider
        case .autocomplete:
            if test.form == .splitFields {
                // The caret at the end of the first half's line, the second half on the next line: before and after it.
                let halves = sentinel.planted.components(separatedBy: "\n")
                rig.host.document = "Note \(control) \(halves[0])\n\(halves[1]) end"
                rig.host.caretOffset = ("Note \(control) \(halves[0])" as NSString).length
                rig.wait(0.2)
                rig.host.type(" ")
                rig.pauseEnds()
                return provider
            } else {
                rig.host.document = "Note \(control) \(sentinel.planted) and "
                rig.host.caretOffset = (rig.host.document as NSString).length
            }
            rig.wait(0.2)
            rig.host.type("we")
            rig.pauseEnds()
            return provider
        case .frontContext:
            rig.window.withLock { $0 = FrontContext(app: "Notes", source: .window(title: "Plans", lines: [
                "Eggs \(control)", "Code \(sentinel.planted)", "Coffee",
            ])) }
            rig.pick("question")
            rig.host.type("summarize this")
            rig.host.settle(timeout: 5) { rig.host.panel?.rows.first?.comment.hasPrefix("Notes:") == true }
            rig.send()
            return provider
        default:
            return { _ in false }
        }
    }
}
