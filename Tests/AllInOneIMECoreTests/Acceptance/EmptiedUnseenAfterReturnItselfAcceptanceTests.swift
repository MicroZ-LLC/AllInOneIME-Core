import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenAfterReturnItselfAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias TextIn = EmptiedUnseenKeysBetweenAcceptanceTests.TextIn
    typealias PutIn = EmptiedUnseenPanelsBetweenAcceptanceTests.PutIn
    typealias Pastes = TeamsAtPasteGuardAcceptanceTests

    static let movedBack: [(text: String, caret: Int)] = [("see", 2), ("hi there", 7), ("hi there", 5), ("你好好", 2), ("a a", 1)]

    @Test(arguments: Box.reads, Box.Way.keys)
    func afterTextTypedOrPutInTheMagicKeyTypesItself(field: Magic.Field, way: Box.Way) throws {
        for text in TextIn.allCases where text != .snippet {
            for emptied in [false, true] {
                let typist = try AfterReturn.returned(field, input: text.input, by: way)
                if emptied { typist.host.document = "" }
                try text.goesIn(typist)
                AfterReturn.typesItself(typist, "@", text.input, said: "\(field): \(way.rawValue), the text gone \(emptied), \(text.rawValue)")
            }
        }
        for putIn in PutIn.allCases {
            let typist = try AfterReturn.returned(field, by: way)
            try putIn.happens(in: typist)
            AfterReturn.typesItself(typist, said: "\(field): \(way.rawValue), \(putIn.rawValue)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func afterTheSameTextTypedAgainTheMagicKeyTypesItself(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try AfterReturn.returned(field, trigger: trigger, input: input, by: way)
                typist.host.document = ""
                if input == .chinese { typist.rig.pinyin("nihao") } else { typist.type(Box.sent) }
                try #require(typist.host.document == Box.text(in: input), "the premise (the same text again): \(typist.state)")
                AfterReturn.typesItself(typist, trigger, input, said: "\(field), \(input): \(way.rawValue), the same text again")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func afterTextTheFocusAndKeysDoNotBringTheSentTextBack(field: Magic.Field, way: Box.Way) throws {
        for key in AfterReturn.kept {
            let typist = try AfterReturn.returned(field, by: way)
            typist.host.document = ""
            typist.type(Box.sent)
            try AfterReturn.press(key, in: typist)
            AfterReturn.anotherAppAndBack(typist)
            AfterReturn.typesItself(typist, said: "\(field): \(way.rawValue), the same text again, \(key.name), another app")
        }
    }

    private func pasted(_ paste: Box.Named, _ field: Magic.Field, _ way: Box.Way, then told: String) throws -> Box.Typist {
        let typist = try AfterReturn.returned(field, by: way)
        typist.host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        typist.host.clipboard = .text("bob")
        try AfterReturn.press(paste, in: typist)
        typist.host.document = told
        return typist
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func afterAPasteTheMagicKeyTypesItself(field: Magic.Field, way: Box.Way) throws {
        var later: [(typist: Box.Typist, said: String)] = []
        for (name, key) in Pastes.pastes {
            for told in ["bob", Box.sent + "bob", Box.sent, "so there"] {
                let said = "\(field): \(way.rawValue), \(name), \(told) is told"
                AfterReturn.typesItself(try pasted((name, key), field, way, then: told), said: "\(said), at once")
                later.append((try pasted((name, key), field, way, then: told), said))
            }
        }
        Thread.sleep(forTimeInterval: EmptiedUnseenKeysBetweenAcceptanceTests.pasteWindowPassed)
        for (typist, said) in later { AfterReturn.typesItself(typist, said: "\(said), later") }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aFieldThatTellsOtherTextDecides(field: Magic.Field, way: Box.Way) throws {
        for told in ["hi therx", "hi there!", "x", "hi there and this is much more of the same"] {
            for trigger in Magic.allTriggers {
                let typist = try AfterReturn.returned(field, trigger: trigger, by: way)
                typist.host.document = told
                AfterReturn.typesItself(typist, trigger, said: "\(field): \(way.rawValue), then \(told) is told")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aCaretMovedBackInsideTheTextDecides(field: Magic.Field, way: Box.Way) throws {
        for (text, caret) in Self.movedBack {
            for byClick in [false, true] {
                let typist = try Box.typist(field, there: text)
                try AfterReturn.handOn(way, in: typist)
                if byClick { typist.rig.clickInTheField() } else { try AfterReturn.press(AfterReturn.kept[1], in: typist) }
                typist.host.caretOffset = caret
                typist.magicKey()
                let wanted = text.prefix(caret) + "@" + text.dropFirst(caret)
                #expect(typist.rig.idle && typist.host.document == wanted,
                        "\(field): \(text), \(way.rawValue), the caret back at \(caret), by a click \(byClick), @: \(wanted) wanted: \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aSelectionIsStillWhatTheCommandWorksOn(field: Magic.Field, way: Box.Way) throws {
        for selected in [3..<8, 0..<8] {
            let typist = try AfterReturn.returned(field, by: way)
            typist.host.selection = selected
            typist.magicKey()
            let text = typist.host.read(selected)
            #expect(Box.opened(typist, over: Box.sent) && typist.host.composer.selection?.text == text,
                    "\(field): \(way.rawValue), \(selected) selected, @: \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func whereAccessibilitySaysTheBoxIsNotEmptyTheMagicKeyTypesItself(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for offset in [nil, Box.text(in: input).count, 1] {
                for trigger in Magic.allTriggers {
                    let typist = try Box.written(field, trigger: trigger, input: input, before: way)
                    Box.answer(offset, try Box.asked(by: way, in: typist), in: typist)
                    AfterReturn.typesItself(typist, trigger, input, said: "\(field), \(input): \(way.rawValue), the answer \(String(describing: offset))")
                }
            }
        }
    }

    @Test(arguments: Box.reads, AfterReturn.kinds)
    func whereAccessibilitySaysSoToTheKeyInBetweenTheMagicKeyTypesItself(field: Magic.Field, kind: Box.Kind) throws {
        for offset in [nil, Box.sent.count, 1] {
            for key in AfterReturn.kept {
                let typist = try AfterReturn.returned(field, in: kind)
                try AfterReturn.press(key, in: typist)
                Box.answer(offset, try #require(typist.host.caretOffsetReads.last), in: typist)
                AfterReturn.typesItself(typist, said: "\(field), \(kind.rawValue): ⏎, \(key.name), the answer \(String(describing: offset))")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aNewLineOpensTheListAndALetterBehindItDoesNot(field: Magic.Field, way: Box.Way) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let said = "\(field), \(input): \(way.rawValue), a line break is told"
                let line = Box.text(in: input) + "\n"
                let atOnce = try AfterReturn.returned(field, trigger: trigger, input: input, by: way)
                atOnce.host.document = line
                AfterReturn.opens(atOnce, over: line, "\(said), \(trigger)")

                let behind = try AfterReturn.returned(field, trigger: trigger, input: input, by: way)
                behind.host.document = line
                if input == .chinese { behind.rig.pinyin("nihao") } else { behind.type("e") }
                try #require(behind.host.document == line + (input == .chinese ? Box.picked : "e"), "the premise: \(behind.state)")
                AfterReturn.typesItself(behind, trigger, input, said: "\(said), text behind it")
            }
        }
    }

    @Test(arguments: Box.reads, Magic.allTriggers)
    func aReturnThatPutsThePinyinInIsNoSuchReturn(field: Magic.Field, trigger: String) throws {
        for sentBefore in [false, true] {
            for key in [FakeHost.enter, KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")] {
                let typist = sentBefore ? try AfterReturn.returned(field, trigger: trigger, input: .chinese)
                    : try Box.typist(field, trigger: trigger, input: .chinese)
                typist.host.document = ""
                typist.type("nihao")
                let handled = typist.rig.press(key)
                try #require(handled && typist.rig.idle && typist.host.document == "nihao", "the premise (⏎ puts the pinyin in): \(typist.state)")
                AfterReturn.typesItself(typist, trigger, .chinese, said: "\(field): a message sent before \(sentBefore), nihao⏎")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aKeyThatGoesBackOverANewLineLeavesTheTextWhereItWas(field: Magic.Field, way: Box.Way) throws {
        for (key, told, caret) in [(AfterReturn.kept[0], Box.sent, nil), (AfterReturn.kept[1], Box.sent + "\n", 8)] as [(Box.Named, String, Int?)] {
            let typist = try AfterReturn.returned(field, by: way)
            typist.host.document = Box.sent + "\n"
            try AfterReturn.press(key, in: typist)
            (typist.host.document, typist.host.caretOffset) = (told, caret)
            typist.magicKey()
            #expect(typist.rig.idle && typist.host.document == Box.sent + "@" + told.dropFirst(Box.sent.count),
                    "\(field): \(way.rawValue), a line break is told, \(key.name) back behind the text, @: \(typist.state)")
        }
    }
}
