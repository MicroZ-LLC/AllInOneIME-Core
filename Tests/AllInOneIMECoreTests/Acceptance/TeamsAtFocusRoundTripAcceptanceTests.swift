import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 3, finding S6 (N7, maintainer decision a) of the independent review of eff34839: the record survives a blur and a
// focus back into the SAME app, with no key in between, ONLY where `SessionServices.staleAfterBackspace` is true for the
// app (the new shell seam, coordinator decision 0: yes for a web view host such as Microsoft Teams, no for every other
// app). That holds whether or not another app's field took the focus in between: Finder takes no text focus, which was the
// on-screen case. Everywhere else every focus change forgets, as on release-0.7.9.
//
//   - Teams model (stale, lagging; flag true): "nihao ␣ ⌫ ⌫", blur, focus back to Teams directly, "@" opens the list; the
//     same via another app's field (`TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack`); the English typed one too.
//   - Truthful host (flag false), "nihao ␣ ⌫ ⌫", away and back into another field of the same app that tells "你" before
//     the caret: "@" is "你@", no list (the field decides). Likewise a field that tells "好", a character ⌫ took out: "好@".
//   - A terminal or caret-only field (tells nothing), "nihao ␣": away and back, then "@" opens the list (the owner's
//     2026-12-02 rule, `Since.fieldSwitch` and `Since.appSwitch` in TriggerPunctuationAfterOwnCommitAcceptanceTests: no
//     switch of app counts as nothing happened), directly and via another app.
//   - Kept (TeamsAtFocusAndExtraBackspaceAcceptanceTests): after a click the field decides.
// The Teams tests guard the flag (they may pass on eff34839, which keeps the record for every app); the truthful and silent
// ones fail on eff34839 and pass on release-0.7.9.
@Suite(.serialized)
struct TeamsAtFocusRoundTripAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    /// The focus leaves the field and comes back to the same one, no other field in between.
    static func blurAndBack(_ typist: Typist) {
        typist.host.send(.blur)
        typist.host.focus()
    }

    /// Teams model: away and back directly, or via another app, the list opens (pinyin and English).
    @Test(arguments: Backspace.reads, Shows.behind)
    func inTeamsTheRecordSurvivesEitherWay(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for input in Magic.inputs {
                for direct in [true, false] {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input)
                    if input == .chinese {
                        typist.type("nihao")
                        typist.rig.press(FakeHost.space)
                        TeamsAt.backspace(2, in: typist)
                    } else {
                        typist.type("hello")
                        TeamsAt.backspace(5, in: typist)
                    }
                    if direct {
                        Self.blurAndBack(typist)
                    } else {
                        TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: typist.host.document)
                    }
                    typist.magicKey()
                    #expect(typist.listOpen, "\(field), \(shows), \(input), \(direct ? "blur and back" : "via another app"): \(trigger): \(typist.state)")
                }
            }
        }
    }

    /// Truthful host: away and back into another field of the same app: the field decides (it tells "你", or "好" which a ⌫
    /// took out: not held against it): the key's own character, no list.
    @Test(arguments: Backspace.reads)
    func aTruthfulHostForgetsAndTheFieldDecides(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            for (returning, direct) in [("你", false), ("好", false), ("你", true)] {
                let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
                typist.type("nihao")
                typist.rig.press(FakeHost.space)
                TeamsAt.backspace(2, in: typist)
                if direct {
                    typist.host.send(.blur)
                    typist.host.document = returning
                    typist.host.focus()
                } else {
                    TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: returning)
                }
                try Magic.check(typist.rig, types: .chinese)
                typist.magicKey()
                #expect(!typist.listOpen && typist.host.document == returning + Magic.character(trigger, in: .chinese),
                        "\(field), truthful: nihao ␣ ⌫ ⌫ [\(direct ? "blur, another field" : "away") and back, it tells \(returning)] \(trigger): \(typist.state)")
            }
        }
    }

    /// A terminal or caret-only field, "nihao ␣", away and back (directly or via another app): the list opens.
    @Test(arguments: [Magic.Field.unreadable, .caretOnly, .terminal, .terminalMacReads])
    func aSilentFieldForgetsOnEveryFocusChange(field: Magic.Field) throws {
        for direct in [true, false] {
            let typist = Typist(field, .truthful, trigger: "@", input: .chinese)
            try Magic.check(typist.rig, types: .chinese)
            typist.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "你好", "\(field): \(typist.state)")
            if direct {
                Self.blurAndBack(typist)
            } else {
                TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: typist.host.document)
            }
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(direct ? "blur and back" : "via another app"): nihao ␣ [away and back] @: \(typist.state)")
        }
    }
}
