import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Maintainer decisions a and b of round 2 (the magic key in a Microsoft Teams box emptied with ⌫, 0.7.9). Acceptance tests
// written by an author other than the fix's (AGENTS.md rule 11).
//
// On screen (2026-12-18, Teams in pinyin input): "⌫ clears, switch to Finder and back to Teams (a new empty box), @": the
// list does not open, "@" goes into Teams. The field that comes back still tells the character the ⌫ took out.
//
// Decision a: what the session remembers of the ⌫ survives the focus going to another app and coming back to the SAME app
// (Teams): blur, another app's field focused, blurred, the same app's field focused again; the returning field tells
// what it told (the stale character): "ceshi ␣ ⌫ ⌫ [switch] @" opens the list. The English typed equivalent too
// ("hello ⌫×5 [switch] @"). Spec R7 d, clarified: after a mouse click (`caretMayHaveMoved`) the FIELD decides: kept, EXCEPT
// (click round, 2026-12-18, maintainer decision a): in this stale-after-backspace host a click must not make the core believe
// text its own record says ⌫ took out ("nihao ␣ ⌫ ⌫ [switch] click @" opens the list, as without the click), because on the
// Mac the owner's real click back into an emptied Teams box typed the "@" after the stale 测试 instead of opening the list.
// A click into real text still goes by the field (TeamsAtClickReturnAcceptanceTests, TeamsAtClickControlsAcceptanceTests).
// Decision b: one ⌫ more than the memory holds, in an EMPTY box: "ceshi ␣ ⌫ ⌫ ⌫ @", "a ⌫ ⌫ @": the box is still empty
// (a ⌫ there takes nothing): the list opens.
// Decision d: in truthful hosts nothing changes: the field's own text wins where it is fresh.
//
// The rig: `WebViewApps079BackspaceAcceptanceTests.Typist` (`stale`, `lagging`: Teams's web view; `truthful`: TextEdit, Chrome,
// Slack), read with each key and as the Mac reads it. The stand-in engine knows "nihao" (你好), not "ceshi": "nihao ␣ ⌫ ⌫"
// stands for "ceshi ␣ ⌫ ⌫".
//
// Assumptions where the spec leaves room:
//   - The switch (`switchAndBack`): `.blur`; another app's field (bundle id "com.example.other", text of its own) takes the
//     focus; `.blur`; the first app's field takes the focus again with the text it told when it was left (a stale field
//     tells the stale character; a truthful one its truth, or what a test says it tells then). No key between, nothing typed
//     in the other field, no mouse use.
//   - After the switch with the field telling a character the record never deleted ("x" of its own), or nothing, a truthful
//     host's field decides: "x@" with no list; nothing: the list opens.
//   - Known limit (not asserted): Teams, with text of its own before the run AND one ⌫ more than the memory holds: the
//     core cannot know whether the extra ⌫ took one of that text's characters out (the field is behind), so no outcome is
//     asserted.
@Suite(.serialized)
struct TeamsAtFocusAndExtraBackspaceAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    /// The focus leaves for another app's field and comes back to the first app's, which tells `returning`.
    static func switchAndBack(_ typist: Typist, returning: String) {
        let host = typist.host
        let app = host.app
        host.send(.blur)
        host.app = "com.example.other"
        host.document = "other app's text"
        host.caretOffset = nil
        host.focus()
        host.send(.blur)
        host.app = app
        host.document = returning
        host.caretOffset = nil
        host.focus()
    }

    // MARK: - Decision a: the memory survives a switch to another app and back

    /// "nihao ␣ ⌫ ⌫ [away and back, the field still tells 好] @" opens the list, in Teams's model (and with the digit 1 to
    /// pick). Fails today: the focus forgets the memory, the stale 好 is believed.
    @Test(arguments: Backspace.reads, Shows.behind)
    func pinyinThenAwayAndBackTheListOpens(field: Magic.Field, shows: Shows) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                typist.type("nihao")
                typist.rig.press(pick)
                TeamsAt.backspace(2, in: typist)
                Self.switchAndBack(typist, returning: typist.host.document)
                try Magic.check(typist.rig, types: .chinese)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows): nihao \(name) ⌫ ⌫ [away and back] \(trigger): \(typist.state)")
            }
        }
    }

    /// The English typed equivalent: "hello ⌫×5 [away and back] @" opens the list. Fails today for the same reason.
    @Test(arguments: Backspace.reads, Shows.behind)
    func englishThenAwayAndBackTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            typist.type("hello")
            TeamsAt.backspace(5, in: typist)
            Self.switchAndBack(typist, returning: typist.host.document)
            try Magic.check(typist.rig, types: .english)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello ⌫×5 [away and back] \(trigger): \(typist.state)")
        }
    }

    /// Control, passes today and after: a part of it taken out before the switch: the character still before the caret
    /// is what the field tells (it told "好" and "o" are ones ⌫ took out, the memory knows better): the key's own character.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aPartTakenOutThenAwayAndBackNoList(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
            typist.type("nihao")
            typist.rig.press(FakeHost.space)
            typist.backspace()
            Self.switchAndBack(typist, returning: typist.host.document)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): nihao ␣ ⌫ [away and back] \(trigger): \(typist.state)")
        }
    }

    /// Controls, pass today and after: a truthful host coming back. The field tells nothing: the list opens; it tells a
    /// real character it has, one the record never deleted ("x"): the key's own character, no list. (Pinyin and English.)
    @Test(arguments: Backspace.reads)
    func aTruthfulHostComingBackDecides(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            for input in Magic.inputs {
                for (returning, opens) in [("", true), ("x", false), ("hi x", false)] {
                    let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: input)
                    if input == .chinese {
                        typist.type("nihao")
                        typist.rig.press(FakeHost.space)
                        TeamsAt.backspace(2, in: typist)
                    } else {
                        typist.type("hello")
                        TeamsAt.backspace(5, in: typist)
                    }
                    Self.switchAndBack(typist, returning: returning)
                    try Magic.check(typist.rig, types: input)
                    typist.magicKey()
                    let said = "\(field), truthful, \(input): ⌫ through what was put in [away and back, the field tells \(String(reflecting: returning))] \(trigger): \(typist.state)"
                    if opens {
                        #expect(typist.listOpen, "\(said)")
                    } else {
                        #expect(typist.typedItsOwn(Magic.character(trigger, in: input)), "\(said)")
                    }
                }
            }
        }
    }

    /// Changed by the click round (decision a; was a control "after a click the FIELD decides", which believed the stale 好):
    /// a click in the field after the switch (a button used, which the session hears of; the same a button only the system
    /// tells of, `caretMayHaveMoved`): the field still tells "好", a character ⌫ took out, which the record knows: the list
    /// opens, as without the click. Fails today (the click forgets the record, the stale 好 is believed, "好@").
    @Test(arguments: Backspace.reads, Shows.behind)
    func afterAClickAfterTheSwitchTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for byEvent in [true, false] {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                typist.type("nihao")
                typist.rig.press(FakeHost.space)
                TeamsAt.backspace(2, in: typist)
                let told = typist.host.document
                Self.switchAndBack(typist, returning: told)
                if byEvent { typist.rig.clickInTheField() } else { typist.rig.world.button() }
                typist.magicKey()
                #expect(typist.listOpen,
                        "\(field), \(shows): nihao ␣ ⌫ ⌫ [away and back], a click (\(byEvent ? "event" : "system")), \(trigger): \(typist.state)")
            }
        }
    }

    // MARK: - Decision b: one ⌫ more than the memory holds, in an empty box

    /// Teams: "nihao ␣ ⌫ ⌫ ⌫ @" (and "a ⌫ ⌫ @" typed straight in): the box is empty, the extra ⌫ took nothing: the list
    /// opens. Fails today for the stale field (the extra ⌫ forgets the memory, the stale character is believed); the
    /// `lagging` English case passes today (the field has caught up by then).
    @Test(arguments: Backspace.reads, Shows.behind)
    func oneBackspaceMoreInAnEmptyBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for (name, pick) in TeamsAt.picks {
                let pinyin = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                pinyin.type("nihao")
                pinyin.rig.press(pick)
                TeamsAt.backspace(3, in: pinyin)
                pinyin.magicKey()
                #expect(pinyin.listOpen, "\(field), \(shows): nihao \(name) ⌫ ⌫ ⌫ \(trigger): \(pinyin.state)")
            }
            let english = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            english.type("a")
            TeamsAt.backspace(2, in: english)
            english.magicKey()
            #expect(english.listOpen, "\(field), \(shows): a ⌫ ⌫ \(trigger): \(english.state)")
        }
    }

    /// Controls, pass today and after: truthful hosts with text of their own before the run: the extra ⌫ really takes
    /// one of its characters out and the field tells the truth: the field decides ("xy" left: "y" before the caret, no
    /// list); with nothing of its own the extra ⌫ takes nothing: the list opens.
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesAfterTheExtraBackspace(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            for input in Magic.inputs {
                let own = Magic.character(trigger, in: input)
                let before = try TeamsAt.typist(field, .truthful, trigger: trigger, input: input, there: "xyz")
                let empty = try TeamsAt.typist(field, .truthful, trigger: trigger, input: input)
                for typist in [before, empty] {
                    if input == .chinese {
                        typist.type("nihao")
                        typist.rig.press(FakeHost.space)
                        TeamsAt.backspace(3, in: typist)
                    } else {
                        typist.type("a")
                        TeamsAt.backspace(2, in: typist)
                    }
                }
                before.magicKey()
                empty.magicKey()
                #expect(before.host.document == "xy" + own && before.typedItsOwn(own), "\(field), truthful, \(input): xyz there, ⌫ one more than put in, \(trigger): \(before.state)")
                #expect(empty.listOpen, "\(field), truthful, \(input): nothing there, ⌫ one more than put in, \(trigger): \(empty.state)")
            }
        }
    }
}
