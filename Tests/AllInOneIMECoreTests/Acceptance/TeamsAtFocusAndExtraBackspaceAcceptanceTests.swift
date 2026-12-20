import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtFocusAndExtraBackspaceAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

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
