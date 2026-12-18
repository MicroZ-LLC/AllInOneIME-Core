import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The magic key in an emptied Microsoft Teams message box, in Chinese (pinyin) input (0.7.9, on-screen 2026-12-18): the
// acceptance tests (case 0 and decision d of round 2), written by an author other than the fix's (AGENTS.md rule 11).
//
// What was seen (Teams's web view, pinyin input, 4 times): "ceshi ␣ ⌫ ⌫ @" and "测试测试hello ⌫×9 @" in its chat box: the
// list does not open, "@" goes into Teams. In English input the same ("1 ⌫ @", "hello ⌫×5 @") opens it (0.7.9 R7).
//
// The spec: 0.7.9 R7 (`WebViewApps079BackspaceAcceptanceTests`) and AGENTS.md rule 1 (one behaviour in every input):
//   - Text the input method put in for a key (a candidate picked with Space or a digit, a word put in as typed) is before
//     the caret as text typed straight in is: ⌫ alone, passed on to the app, goes back through it as through characters
//     typed straight in (R7 a), and a field that still tells a character ⌫ took out since is behind the ⌫ (R7 d):
//     "你好 ⌫ ⌫ @" opens the list as "1 ⌫ @" does (R7 e).
//   - A character still before the caret is what the field tells, as before (R7 d, e): "你好 ⌫ @" is the key's own
//     character after "你" ("1 2 ⌫ @" is "@" after "1"); "你好 @" (no ⌫) is "你好@".
//   - Decision d (maintainer): in truthful hosts nothing changes: the field's own text wins where it is fresh.
//
// The rig is `WebViewApps079BackspaceAcceptanceTests.Typist`: "Teams's web view" is its `stale` field (it tells the text
// as before every ⌫ until a character is typed) and `lagging` one (one ⌫ behind), each read with each key and as the Mac
// reads it. "Truthful hosts" (TextEdit, Chrome, Slack): `Shows.truthful`. "WeChat, a terminal": `Field.silent`.
//
// Assumptions where the spec leaves room:
//   - The stand-in engine knows "nihao" (你好), not "ceshi" (it would put "ceshi" in as typed): "nihao ␣ ⌫ ⌫ @" stands
//     for the on-screen "ceshi ␣ ⌫ ⌫ @", two characters picked, two taken out. "nihao ␣ hello ␣ ⌫×7 @" is the second sequence.
//   - "Picked": with Space and with the digit 1 (the first row): both put in the same text.
//   - "Opens": the command list is open, the magic key held. "The key's own character": no list, nothing pending, the
//     field's text ending with what the key types in Chinese input (！ ¥ …… for ! $ ^, else the symbol). Every
//     choosable magic key is tried; @ is the one the owner pressed.
//   - The field catches up with no ⌫ before what pinyin puts in: these tests type pinyin before any ⌫.
//   - Where the field tells nothing of its text (WeChat's, a terminal) the owner's 2026-12-02 rule holds
//     (`Since.backspace`, TriggerPunctuationAfterOwnCommitAcceptanceTests): the input method's own last text counts only if
//     nothing happened since, a ⌫ included: "nihao ␣ ⌫ @" opens the list, as today. These tests are controls.
@Suite(.serialized)
struct TeamsAtPinyinBackspaceAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    // MARK: - An emptied field, behind the ⌫ (Teams's web view): the list opens

    /// "nihao ␣ ⌫ ⌫ @" (and "nihao 1 ⌫ ⌫ @"): "你好" picked, both taken out again, then the magic key in a field that still
    /// tells "好" (or, one ⌫ behind, "你") before the caret: the list opens, as "1 ⌫ @" does. Fails today: "@" goes in.
    @Test(arguments: Backspace.reads, Shows.behind)
    func pinyinPickedThenBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                typist.type("nihao")
                typist.rig.press(pick)
                try #require(typist.host.document == "你好" && typist.rig.idle, "\(field), \(shows): \(typist.state)")
                TeamsAt.backspace(2, in: typist)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows): nihao \(name) ⌫ ⌫ \(trigger): \(typist.state)")
            }
        }
    }

    /// "nihao ␣ hello ␣ ⌫×7 @": "你好" and "hello" picked one after the other, all of it taken out again, then the magic
    /// key in a field that still tells "o" (or one ⌫ behind, "h") before the caret: the list opens. Fails today.
    @Test(arguments: Backspace.reads, Shows.behind)
    func twoPicksBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                for letters in ["nihao", "hello"] {
                    typist.type(letters)
                    typist.rig.press(pick)
                }
                try #require(typist.host.document == "你好hello" && typist.rig.idle, "\(field), \(shows): \(typist.state)")
                TeamsAt.backspace(7, in: typist)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows): nihao \(name) hello \(name) ⌫×7 \(trigger): \(typist.state)")
            }
        }
    }

    /// Control, passes today and after: the same in English input, typed straight in: "hello ⌫×5 @" opens the list
    /// (R7 e).
    @Test(arguments: Backspace.reads, Shows.behind)
    func englishTypedThenBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            typist.type("hello")
            try #require(typist.host.document == "hello", "\(field), \(shows): \(typist.state)")
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello ⌫×5 \(trigger): \(typist.state)")
        }
    }

    // MARK: - A character still before the caret stays what it is (partial ⌫)

    /// Control, passes today and after: in a field behind the ⌫, what pinyin put in and no ⌫ took out is before the
    /// caret: "nihao ␣ @" is "你好@"; "nihao ␣ ⌫ @" (the field still tells "好") is the key's own character after "你";
    /// "nihao ␣ hello ␣ ⌫×5 @" and "⌫×6" (the field tells a letter ⌫ took out) are the key's own character after "好",
    /// after "你". No list. (Today these hold because the field is believed; after the fix, because the memory is.)
    @Test(arguments: Backspace.reads, Shows.behind)
    func aCharacterStillBeforeTheCaretIsBelieved(field: Magic.Field, shows: Shows) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let own = Magic.character(trigger, in: .chinese)
                let none = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                none.type("nihao")
                none.rig.press(pick)
                none.magicKey()
                #expect(none.host.document == "你好" + own && TeamsAt.typedItsOwn(none, trigger, .chinese),
                        "\(field), \(shows): nihao \(name) \(trigger): \(none.state)")

                let one = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                one.type("nihao")
                one.rig.press(pick)
                one.backspace()
                one.magicKey()
                #expect(TeamsAt.typedItsOwn(one, trigger, .chinese), "\(field), \(shows): nihao \(name) ⌫ \(trigger): \(one.state)")

                for count in [5, 6] {
                    let word = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                    for letters in ["nihao", "hello"] {
                        word.type(letters)
                        word.rig.press(pick)
                    }
                    TeamsAt.backspace(count, in: word)
                    word.magicKey()
                    #expect(TeamsAt.typedItsOwn(word, trigger, .chinese),
                            "\(field), \(shows): nihao \(name) hello \(name) ⌫×\(count) \(trigger): \(word.state)")
                }
            }
        }
    }

    // MARK: - Decision d: a field that tells the truth, or nothing

    /// Control, passes today and after: a field that shows each ⌫ at once: "nihao ␣ ⌫ ⌫ @" (it tells nothing before the
    /// caret) opens the list; "nihao ␣ ⌫ @" (it tells "你") is the key's own character after "你".
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesAfterPinyin(field: Magic.Field) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let emptied = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
                emptied.type("nihao")
                emptied.rig.press(pick)
                TeamsAt.backspace(2, in: emptied)
                try #require(emptied.host.document.isEmpty, "\(field): \(emptied.state)")
                emptied.magicKey()
                #expect(emptied.listOpen && emptied.host.document.isEmpty,
                        "\(field): nihao \(name) ⌫ ⌫ \(trigger): \(emptied.state)")

                let one = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
                one.type("nihao")
                one.rig.press(pick)
                one.backspace()
                one.magicKey()
                #expect(one.host.document == "你" + Magic.character(trigger, in: .chinese) && TeamsAt.typedItsOwn(one, trigger, .chinese),
                        "\(field): nihao \(name) ⌫ \(trigger): \(one.state)")
            }
        }
    }

    /// Where the field tells nothing of its text (WeChat's, a terminal): control, passes today and after: "nihao ␣ ⌫ ⌫ @"
    /// opens the list, as "a b ⌫ ⌫ @" does there.
    @Test(arguments: Magic.Field.silent)
    func whereTheFieldTellsNothingPinyinBackspacedOutOpens(field: Magic.Field) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let rig = Magic.Rig(field, trigger: trigger)
                try Magic.check(rig, types: .chinese)
                rig.pinyin("nihao", pick: pick)
                try #require(rig.document == "你好" && !rig.host.composer.isComposing, "\(field): \(rig.state)")
                rig.press(Backspace.backspace)
                rig.press(Backspace.backspace)
                rig.magicKey()
                #expect(rig.listOpen, "\(field): nihao \(name) ⌫ ⌫ \(trigger): \(rig.state)")
            }
        }
    }

    /// Where the field tells nothing of its text, the owner's 2026-12-02 rule holds (`Since.backspace` in
    /// TriggerPunctuationAfterOwnCommitAcceptanceTests): the input method's own last text counts only if nothing happened
    /// since, a ⌫ included. So "nihao ␣ ⌫ @" opens the list (the ⌫ reached into what the pick put in), as today; "nihao ␣
    /// @" is "你好@". Controls: both pass at d92d11a6 and after.
    @Test(arguments: Magic.Field.silent)
    func whereTheFieldTellsNothingABackspaceIntoAPickOpensTheList(field: Magic.Field) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let own = Magic.character(trigger, in: .chinese)
                let whole = Magic.Rig(field, trigger: trigger)
                try Magic.check(whole, types: .chinese)
                whole.pinyin("nihao", pick: pick)
                whole.magicKey()
                #expect(!whole.listOpen && whole.idle && whole.document == "你好" + own,
                        "\(field): nihao \(name) \(trigger): \(whole.state)")

                let partly = Magic.Rig(field, trigger: trigger)
                partly.pinyin("nihao", pick: pick)
                partly.press(Backspace.backspace)
                partly.magicKey()
                #expect(partly.listOpen, "\(field): nihao \(name) ⌫ \(trigger): \(partly.state)")
            }
        }
    }

    /// Control, passes today and after: a terminal's "user@host": English input, "user" typed, the magic key: its own
    /// character, no list (mid-word).
    @Test(arguments: Magic.Field.silent)
    func aTerminalsUserAtIsNoCommand(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let rig = Magic.Rig(field, trigger: trigger, input: .english)
            try Magic.check(rig, types: .english)
            rig.type("user")
            rig.magicKey()
            #expect(!rig.listOpen && rig.idle && rig.document == "user" + trigger, "\(field): user \(trigger): \(rig.state)")
        }
    }
}
