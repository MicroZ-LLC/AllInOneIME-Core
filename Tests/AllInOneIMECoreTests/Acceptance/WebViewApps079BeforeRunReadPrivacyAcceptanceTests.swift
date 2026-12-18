import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The read of what is before a run of characters typed straight in (Core PR #19: asked once the run's first key is
// answered, off the key's path) is made ONLY in a field KNOWN not to be a password field: one of Core PR #19's
// independent review's findings at aae8717 (2026-12-18), in scope by the maintainer's decision. The acceptance test,
// written by an author other than the implementation's (AGENTS.md rule 11). A reproduction: the named test fails at
// aae8717 for the reason given with it.
//
// The decision (the maintainer, on the review): "the read must never be requested unless the field is KNOWN not to be a
// password field (.no classification, not .unknown)". The lead's decision on the PR (2026-12-17,
// WebViewApps079RunStartReadAcceptanceTests) already said "no read until the field is known not to be a password field".
//
// The finding ("The new read can be requested for an unclassified password field", InputSession+CaretCharacter.swift:42):
// the read is gated by `fieldMayNotBeRead()`, which lets a command read a field the shell couldn't tell
// (`PasswordField.unknown`) in an app that tells no field (`FieldInfo.tellsNoField`: WeChat, where unknown is all the
// shell can ever answer). That exception is the owner's for a command's reads of the selection (WeChatSelectionAcceptanceTests);
// the new background read inherits it, so in WeChat it reads the text before the caret of a field not known to be none.
//
// The rig is MagicKeyAtStartAcceptanceTests' (`Magic.Rig`, `FakeHost`), in WeChat's field (`com.tencent.xinWeChat`; it
// starts in Chinese input, its own default), read as the Mac reads it (`macReads`: what the session asks for) or telling
// nothing of its text with a key (`unreadable`: WeChat's as the Mac sees it today). What counts as a read is
// WebViewApps079RunStartReadAcceptanceTests' (`asksTheShell`: any output asking the shell for something the same keys
// didn't ask before the pull request), so nothing here names the read itself.
//
// Assumptions where the decision leaves room:
//   - "Requested" is any such output, with the key or after it, for any key of a run (its first key, its ⌫s, Return,
//     the next run's first key).
//   - The key's own read of the character before the caret for the magic key (`InputSession.fieldWants`) is not this
//     read: it predates the pull request and is not tested here.
//   - Controls: WeChat's field told none (`.no`) asks once after the run's first key (as any field told none does:
//     `theRunsFirstKeyAsksOnceAfterItIsAnswered`), which shows the rig sees the read; another app's field the shell
//     couldn't tell, and WeChat's told a password field, ask nothing (as at aae8717).
@Suite(.serialized)
struct WebViewApps079BeforeRunReadPrivacyAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Read = WebViewApps079RunStartReadAcceptanceTests

    static let weChat = "com.tencent.xinWeChat"
    static let other = "com.example.other"

    /// The fields the run's first key tells nothing before the caret with (the read would be made after it).
    static let fields: [Magic.Field] = [.macReads, .unreadable]

    /// A field of `app`, `field` its kind, Chinese input, "100" in it; whether it is a password field told as `told` says
    /// (nil: the shell couldn't tell, `PasswordField.unknown`).
    static func rig(_ field: Magic.Field, app: String, told: Bool?, sourceLocation: SourceLocation = #_sourceLocation) throws -> Magic.Rig {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        rig.host.send(.blur)
        rig.host.app = app
        rig.host.cannotTellPasswordField = told == nil
        rig.host.passwordField = told == true
        rig.host.focus()
        rig.host.send(.passwordField(told, focus: rig.host.session.fieldSession))
        try Magic.check(rig, types: .chinese, sourceLocation: sourceLocation)
        let known: InputSession.PasswordField = told == nil ? .unknown : told == true ? .yes : .no
        try #require(rig.host.session.passwordField == known && !rig.host.session.secureInputActive(),
                     "the premise, \(app): the field told \(known), secure input off", sourceLocation: sourceLocation)
        rig.host.document = "100"
        return rig
    }

    /// The keys of two runs: "0" (a run's first key after text already there), "1", ⌫ ⌫ (the run out again), ⌫ (one
    /// more), Return, "␣" (the next run's first key), "2".
    static let keys = ["0", "1", "⌫", "⌫", "⌫", "⏎", " ", "2"]

    /// What each of `keys` asks the shell for in `rig`, with the key or after it (`Read.asksTheShell`).
    static func reads(_ rig: Magic.Rig) -> [(key: String, reads: [SessionOutput])] {
        keys.map { key in
            let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: key)
            let start = rig.host.outputs.count
            rig.press(event)
            if key == "⌫", !rig.host.document.isEmpty { rig.host.document.removeLast() }  // the app's ⌫
            if key == "⏎" { rig.host.document += "\n" }  // the app's new line
            return (key, Array(rig.host.outputs[start...].filter(Read.asksTheShell)))
        }
    }

    /// The finding: WeChat's field, the shell unable to tell whether it is a password field (unknown, secure input off):
    /// no key of the runs makes the read, nor any other read the same keys didn't make before the pull request. Fails at
    /// aae8717: the run's first key ("0", and "␣" after Return) asks for the characters before the caret after it.
    @Test(arguments: Self.fields)
    func noReadInWeChatsFieldNotKnownToBeNone(field: Magic.Field) throws {
        let rig = try Self.rig(field, app: Self.weChat, told: nil)
        for (key, reads) in Self.reads(rig) {
            #expect(reads.isEmpty, "\(field), WeChat, the field unknown: \(String(reflecting: key)) asks the shell \(reads)")
        }
    }

    /// Controls (pass at aae8717): another app's field the shell couldn't tell, and WeChat's told a password field, ask
    /// nothing; WeChat's told none asks once after the run's first key ("0"), nothing with its other keys but the next
    /// run's first ("␣", at most once).
    @Test(arguments: Self.fields)
    func theReadInWeChatsFieldControls(field: Magic.Field) throws {
        for (app, told) in [(Self.other, nil), (Self.weChat, true)] as [(String, Bool?)] {
            let rig = try Self.rig(field, app: app, told: told)
            for (key, reads) in Self.reads(rig) {
                #expect(reads.isEmpty, "\(field), \(app), told \(String(describing: told)): \(String(reflecting: key)) asks the shell \(reads)")
            }
        }
        let none = try Self.rig(field, app: Self.weChat, told: false)
        for (key, reads) in Self.reads(none) {
            let wanted = key == "0" ? 1 : 0, most = key == " " ? 1 : wanted
            #expect(reads.count >= wanted && reads.count <= most,
                    "\(field), WeChat, told none: \(String(reflecting: key)) asks the shell \(reads), \(wanted)…\(most) wanted")
        }
    }
}
