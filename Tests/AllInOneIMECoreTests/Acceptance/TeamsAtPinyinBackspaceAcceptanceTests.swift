import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtPinyinBackspaceAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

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
