import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// WHEN the session reads the character before a run of characters typed straight in (Core PR #19, round 2). The
// acceptance tests, written by an author other than the implementation's (AGENTS.md rule 11), from the lead's binding
// decision on the PR's independent review (2026-12-17) and the review's findings 1, 4 and 5.
//
// The decision:
//   - "NO new read on a key's path." What is before a run (`LastTyped.beforeRun`: what the magic key and digit punctuation
//     go by once ⌫ took the whole run out again) is read off the key's path, after the run's first key was answered, the
//     way the shell is asked whether the field is a password field (`InputSession.askPasswordField`: an output the shell
//     answers later, `SessionOutput.readPasswordField` / `SessionEvent.passwordField`), never a wait.
//   - So the first key of a run asks the field, with the key (`InputSession.fieldWants(for:given:)`), exactly what it
//     asked before the pull request (origin/release-0.7.9), after Return, an arrow, Tab, a commit, an emptied run, in
//     English and in pinyin.
//   - Privacy (finding 4): no read until the field is known not to be a password field (`passwordField(for:)`,
//     `fieldMayBeRead`), and never in a secure field, a terminal or a password manager.
//   - One behaviour everywhere: no app is named anywhere here.
//
// The rig is MagicKeyAtStartAcceptanceTests' (`Magic.Rig`: a field's session in `FakeHost`, the stand-in rime-ice engine,
// the app typing what the session lets through). What a key asks is what a shell that reads only what is wanted reads
// for it before handing it on (`FakeHost.context(wantedFor:)`: asked again until it wants nothing more). The keys' cost
// on a slow host is RunStartSlowHostAcceptanceTests' (the host tests' rig, which counts the host's calls).
//
// Assumptions where the decision leaves room:
//   - "What it asked before" was measured on origin/release-0.7.9 with this rig (2026-12-17): whether secure input is on,
//     nothing else, for every key below, the field told no password field; at 08db4e3 the first key of a run also asks
//     the character before the caret (`.beforeCaret`). The same set in the fields where nothing may be read.
//   - "A read" off the key's path is an output asking the shell for something (`SessionOutput`). Before the pull request
//     these keys made two: whether the field is a password field (`readPasswordField`) and the conversation the field is
//     in, for its input language (`readConversation`). Where the field may not be read, any other output that asks the
//     shell (an existing read, or one made for the run) is one this decision forbids (`asksTheShell`).
@Suite(.serialized)
struct WebViewApps079RunStartReadAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")

    /// Keys that may start a run: a letter (pinyin in Chinese input: it composes), a digit, a space, a capital with Caps
    /// Lock on (straight in, in any input).
    static let firstKeys: [(name: String, key: KeyEvent)] = [
        ("a", KeyEvent(keyCode: 0, characters: "a")), ("1", KeyEvent(keyCode: 0, characters: "1")), ("␣", FakeHost.space),
        ("⇪A", KeyEvent(keyCode: 0, characters: "A", modifiers: .capsLock)),
    ]

    /// What comes before the key, in `input`, and the field's text then: nothing (a new field); Return, an arrow, Tab
    /// after characters typed; a commit by the input method (English: "@x" put in as typed with Esc from the command
    /// list; Chinese: 你好 picked with Space); a run ⌫ took out and one more ⌫ (nothing known); and, never a run's
    /// first key, a run ⌫ took out ("1 ⌫") and a character typed (the run's second key).
    static func befores(_ input: Language) -> [(name: String, keys: (Magic.Rig) -> Void, document: String)] {
        let typed = input == .english ? "hello" : "12", one = input == .english ? "a" : "1"
        let commit: (name: String, keys: (Magic.Rig) -> Void, document: String) = input == .english
            ? ("a commit (@x, Esc)", { rig in rig.magicKey(); rig.type("x"); rig.press(FakeHost.escape) }, "@x")
            : ("a commit (你好)", { rig in rig.pinyin("nihao") }, "你好")
        return [
            ("nothing", { _ in }, ""),
            ("Return", { rig in rig.type(typed); rig.press(FakeHost.enter); rig.host.document += "\n" }, typed + "\n"),
            ("←", { rig in rig.type(typed); rig.press(Self.left) }, typed),
            ("Tab", { rig in rig.type(typed); rig.press(FakeHost.tab) }, typed),
            commit,
            ("an emptied run", { rig in rig.type(one); Self.backspace(rig); Self.backspace(rig) }, ""),
            ("a run ⌫ took out", { rig in rig.type(one); Self.backspace(rig) }, ""),
            ("a character typed", { rig in rig.type(one) }, one),
        ]
    }

    /// ⌫ alone, and the app's ⌫ in the field (`FakeHost` types none itself).
    static func backspace(_ rig: Magic.Rig) {
        rig.press(Backspace.backspace)
        if !rig.host.document.isEmpty { rig.host.document.removeLast() }
    }

    /// A field with nothing in it, `field` its kind, typing in `input`, told no password field (the case the read would
    /// be allowed in).
    static func toldNone(_ field: Magic.Field, input: Language, sourceLocation: SourceLocation = #_sourceLocation) throws -> Magic.Rig {
        let rig = Magic.Rig(field, trigger: "@", input: input)
        try Magic.check(rig, types: input, sourceLocation: sourceLocation)
        rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
        return rig
    }

    /// What `key` asks of the field in `rig` before it is handed on.
    static func asked(_ key: KeyEvent, in rig: Magic.Rig) -> FieldContext.Parts { rig.host.context(wantedFor: key).read }

    static func describe(_ parts: FieldContext.Parts) -> String {
        let names: [(FieldContext.Parts, String)] = [(.secure, "secure"), (.selectedRange, "selectedRange"),
                                                     (.selection, "selection"), (.beforeCaret, "beforeCaret"),
                                                     (.text, "text"), (.passwordField, "passwordField")]
        return "[" + names.filter { parts.contains($0.0) }.map(\.1).joined(separator: ", ") + "]"
    }

    /// Whether `output` asks the shell for something these keys didn't ask before the pull request: anything but what goes
    /// in, the panel, a notice, a timer, the keyboard layout, autocomplete's gray text, whether the field is a password
    /// field (`readPasswordField`) and the conversation for the input language (`readConversation`).
    static func asksTheShell(_ output: SessionOutput) -> Bool {
        switch output {
        case .commit, .commitAfterKey, .replace, .checkNextReplace, .rowByKey, .rowsTookKey, .typeOut, .moveCaret, .panel,
             .notice, .noticeElsewhere, .startTimer, .keyboardLayout, .ghost, .readPasswordField, .readConversation:
            return false
        default:
            return true
        }
    }

    // MARK: - (a) No key waits for a read: what it asks is what it asked before

    /// Told no password field, in English and Chinese input, read with each key or as the Mac reads it: after nothing,
    /// Return, an arrow, Tab, a commit, an emptied run (and, as controls, after "1 ⌫" and in a run's middle), a letter, a
    /// digit, a space and a capital with Caps Lock each ask whether secure input is on and nothing else, as before the
    /// pull request: never the character before the caret (08db4e3 asks it of the first key of every run).
    @Test(arguments: Backspace.reads, Magic.inputs)
    func theFirstKeyOfARunAsksWhatItAskedBefore(field: Magic.Field, input: Language) throws {
        for (before, keys, document) in Self.befores(input) {
            for (name, key) in Self.firstKeys {
                let rig = try Self.toldNone(field, input: input)
                keys(rig)
                try #require(rig.document == document && rig.host.composer.draft.isEmpty,
                             "the premise, \(field), \(input), after \(before): \(rig.state)")
                let asked = Self.asked(key, in: rig)
                #expect(asked == [.secure], "\(field), \(input): \(name) after \(before) asks \(Self.describe(asked)), [secure] wanted")
            }
        }
    }

    /// A whole run, key by key, in a field with text already there ("100", English; "100", Chinese, digits and spaces
    /// straight in), the field told no password field: no key of it asks more than whether secure input is on, the first
    /// included, and the run's own ⌫s neither; again after Return. (The magic key that follows reads the character before
    /// the caret as it always did: `MagicKeyAtStartAcceptanceTests.theMagicKeyAsksForTheCharacterBeforeTheCaret`.)
    @Test(arguments: Backspace.reads, Magic.inputs)
    func noKeyOfARunAsksMore(field: Magic.Field, input: Language) throws {
        let rig = try Self.toldNone(field, input: input)
        rig.host.document = "100"
        let keys: [String] = input == .english ? ["0", "a", "⌫", "⌫", "⏎", "b", " ", "⌫"] : ["0", " ", "⌫", "⌫", "⏎", "2", "3", "⌫"]
        for key in keys {
            let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: key)
            let asked = Self.asked(event, in: rig)
            #expect(asked == [.secure], "\(field), \(input): \(key) in \(String(reflecting: rig.document)) asks \(Self.describe(asked))")
            rig.press(event)
        }
    }

    // MARK: - (e) No read where the field may not be read (finding 4)

    /// Fields where nothing may be read for a run: not told yet whether it is a password field (asked, the answer not
    /// back: `fieldReadsWait`), one the shell couldn't tell (no Accessibility: `cannotTellPasswordField`), one told a
    /// password field (secure input off: Accessibility tells an `AXSecureTextField`), secure input on, a terminal, a
    /// password manager's field (1Password's).
    enum Unreadable: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case notToldYet, couldNotTell, passwordField, secureInput, terminal, passwordManager
        var testDescription: String { rawValue }

        /// The field, read as `field` says (a terminal's as its kind of terminal), typing in `input`.
        func rig(_ field: Magic.Field, input: Language) -> Magic.Rig {
            let kind: Magic.Field = self == .terminal ? (field == .macReads ? .terminalMacReads : .terminal) : field
            let rig = Magic.Rig(kind, trigger: "@", input: input, secure: self == .secureInput)
            switch self {
            case .notToldYet: rig.host.fieldReadsWait = true  // the answer to the focus's question held back
            case .couldNotTell: rig.host.cannotTellPasswordField = true
            case .passwordField: rig.host.passwordField = true
            case .passwordManager:
                rig.host.send(.blur)
                rig.host.app = "com.1password.1password"
                rig.host.focus()
            case .secureInput, .terminal: break
            }
            return rig
        }
    }

    /// In each such field, English and Chinese input, "100" there: a run typed key by key (its first key, its ⌫s, a ⌫ more,
    /// Return, another run's first key). No key of the runs asks for the character before the caret (nor anything
    /// but whether secure input is on), and no key makes a read the same keys didn't make before the pull request
    /// (`asksTheShell`): neither with the key nor after it. (08db4e3 reads the character before the caret with the first
    /// key of a run where the field isn't told yet, can't be told, or is told a password field.)
    @Test(arguments: Unreadable.allCases, Backspace.reads)
    func noReadWhereTheFieldMayNotBeRead(unreadable: Unreadable, field: Magic.Field) throws {
        for input in Magic.inputs {
            let rig = unreadable.rig(field, input: input)
            try Magic.check(rig, types: input)
            rig.host.document = "100"
            let keys: [String] = input == .english ? ["0", "x", "⌫", "⌫", "⌫", "⏎", "a"] : ["0", "1", "⌫", "⌫", "⌫", "⏎", " "]
            for key in keys {
                let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                    : KeyEvent(keyCode: 0, characters: key)
                let asked = Self.asked(event, in: rig)
                #expect(asked == [.secure], "\(unreadable), \(field), \(input): \(key) asks \(Self.describe(asked))")
                let start = rig.host.outputs.count
                rig.press(event)
                let reads = rig.host.outputs[start...].filter(Self.asksTheShell)
                #expect(reads.isEmpty, "\(unreadable), \(field), \(input): \(key) asks the shell \(reads)")
            }
        }
    }

    /// Where the field may be read (told no password field), "100" there, read as the Mac reads it: the read is asked
    /// once the run's first key is answered, one output asking the shell (`asksTheShell`), and only then: "0" (a run's
    /// first key after text already there) asks it, and so does "a" after Return (English; " " in Chinese input); a run's
    /// middle key, Return, a ⌫ the run goes back through, a character typed after it ("a ⌫ 2": the same run's caret,
    /// what was before it still known) and the ⌫s that empty it ask nothing; the first key of a run after a ⌫ on the emptied
    /// run (the field may still be behind that ⌫: finding 2) one at most. Read with each key (TextEdit's: what is before
    /// the run comes with its first key), one at most where the Mac's asks one. (08db4e3 asks nothing after a key: it reads
    /// with it.)
    @Test(arguments: Backspace.reads, Magic.inputs)
    func theRunsFirstKeyAsksOnceAfterItIsAnswered(field: Magic.Field, input: Language) throws {
        let rig = try Self.toldNone(field, input: input)
        rig.host.document = "100"
        // Each key, and how many reads it asks after it: exactly (`true`), or at most (`false`).
        let keys: [(key: String, reads: Int, exactly: Bool)] = [
            ("0", 1, true), (input == .english ? "x" : "1", 0, true), ("⏎", 0, true), (input == .english ? "a" : " ", 1, true),
            ("⌫", 0, true), ("2", 0, true), ("⌫", 0, true), ("⌫", 0, true), ("⌫", 0, true), ("3", 1, false),
        ]
        for (key, count, exactly) in keys {
            let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: key)
            let start = rig.host.outputs.count
            rig.press(event)
            let reads = rig.host.outputs[start...].filter(Self.asksTheShell)
            if field == .macReads, exactly {
                #expect(reads.count == count, "\(field), \(input): \(key) asks the shell \(reads), \(count) wanted")
            } else {
                #expect(reads.count <= count, "\(field), \(input): \(key) asks the shell \(reads), \(count) at most")
            }
        }
    }
}
