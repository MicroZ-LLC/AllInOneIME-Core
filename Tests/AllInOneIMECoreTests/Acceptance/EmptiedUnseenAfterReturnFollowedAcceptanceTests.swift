import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenAfterReturnFollowedAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Closed = EmptiedUnseenPanelsBetweenAcceptanceTests.Closed
    typealias Reply = EmptiedUnseenReplyAcceptanceTests
    typealias Late = (typed: String, atReturn: String, atKey: String)

    static let backspace = AfterReturn.kept[0]
    static let left = AfterReturn.kept[1]
    static let right = AfterReturn.kept[2]
    static let keptText: [(typed: String, atReturn: String)] = [("hi there", "hi there"), ("see", "see"), ("a a", "a a")]
    static let keptAndLate: [(typed: String, atReturn: String)] = [("see", "se"), ("hello", "hel"), ("ok", ""), ("oo", "")]
    static let late: [Late] = [("hi there", "hi th", "hi there"), ("hi there", "hi ther", "hi ther"), ("hello", "hell", "hello"), ("ok", "", "ok")]

    private func kept(_ field: Magic.Field, _ way: Box.Way, _ text: (typed: String, atReturn: String)) throws -> Box.Typist {
        let typist = try Box.typist(field)
        typist.type(text.typed)
        typist.host.document = text.atReturn
        try AfterReturn.handOn(way, in: typist)
        typist.host.document = text.typed
        return typist
    }

    private func goesBackIntoTheText(_ field: Magic.Field, _ way: Box.Way, _ text: (typed: String, atReturn: String)) throws {
        let said = "\(field): \(text.typed), \(way.rawValue) while \(String(reflecting: text.atReturn)) is told"
        let shorter = String(text.typed.dropLast())
        let deleted = try kept(field, way, text)
        try AfterReturn.press(Self.backspace, in: deleted)
        deleted.host.document = shorter
        AfterReturn.typesItself(deleted, said: "\(said), ⌫ takes the last character")

        let moved = try kept(field, way, text)
        try AfterReturn.press(Self.left, in: moved)
        moved.host.caretOffset = shorter.count
        moved.magicKey()
        #expect(moved.rig.idle && moved.host.document == shorter + "@" + text.typed.suffix(1), "\(said), ← before the last character, @: \(moved.state)")
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aKeyThatGoesBackIntoKeptTextLeavesTheMagicKeyItsCharacter(field: Magic.Field, way: Box.Way) throws {
        for text in Self.keptText { try goesBackIntoTheText(field, way, text) }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func alsoIntoKeptTextThatWasToldLate(field: Magic.Field, way: Box.Way) throws {
        for text in Self.keptAndLate { try goesBackIntoTheText(field, way, text) }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aCaretThatWentAwayAndCameBackShowsThatTheTextIsThere(field: Magic.Field, way: Box.Way) throws {
        let typist = try AfterReturn.returned(field, by: way)
        try AfterReturn.press(Self.left, in: typist)
        typist.host.caretOffset = 7
        try AfterReturn.press(Self.right, in: typist)
        typist.host.caretOffset = 8
        AfterReturn.typesItself(typist, said: "\(field): \(way.rawValue), ← →")
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func keysAfterALateFieldLeaveTheListOpen(field: Magic.Field, way: Box.Way) throws {
        for (typed, atReturn, atKey) in Self.late {
            for key in AfterReturn.kept {
                let typist = try kept(field, way, (typed, atReturn))
                typist.host.document = atKey
                try AfterReturn.press(key, in: typist)
                typist.host.document = typed
                AfterReturn.opens(typist, over: typed, "\(field): \(typed), \(way.rawValue) while \(atReturn) is told, \(key.name) while \(atKey) is told")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aNewLineThatTheFieldTellsLateIsANewLine(field: Magic.Field, way: Box.Way) throws {
        let line = Box.sent + "\n"
        for key in AfterReturn.kept {
            let said = "\(field): \(way.rawValue), \(key.name) before the line break is told"
            let opens = try AfterReturn.returned(field, by: way)
            try AfterReturn.press(key, in: opens)
            opens.host.document = line
            AfterReturn.opens(opens, over: line, said)

            let letter = try AfterReturn.returned(field, by: way)
            try AfterReturn.press(key, in: letter)
            letter.host.document = line
            letter.type("e")
            AfterReturn.typesItself(letter, said: "\(said), e")

            let back = try AfterReturn.returned(field, by: way)
            try AfterReturn.press(key, in: back)
            back.host.document = line
            try AfterReturn.press(Self.backspace, in: back)
            back.host.document = Box.sent
            AfterReturn.typesItself(back, said: "\(said), ⌫ takes the line break out")
        }
        let typedAtOnce = try AfterReturn.returned(field, by: way)
        typedAtOnce.type("e")
        typedAtOnce.host.document = line + "e"
        AfterReturn.typesItself(typedAtOnce, said: "\(field): \(way.rawValue), e before the line break is told")
    }

    @Test(arguments: Box.reads, Closed.allCases)
    func aPanelThatOnlyTookKeysLeavesTheListOpen(field: Magic.Field, closed: Closed) throws {
        for way in Box.Way.keys {
            let typist = try AfterReturn.returned(field, input: closed.input, by: way)
            try closed.happens(in: typist)
            AfterReturn.opens(typist, over: Box.text(in: closed.input), "\(field): \(way.rawValue), \(closed.rawValue), no answer")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func keysPressedWhileLookingAtAnotherAppLeaveTheListOpen(field: Magic.Field, way: Box.Way) throws {
        for key in AfterReturn.kept + AfterReturn.ending {
            let typist = try AfterReturn.returned(field, by: way)
            let host = typist.host, app = host.app
            host.send(.blur)
            (host.app, host.document) = ("com.example.other", "a note")
            host.focus()
            try AfterReturn.press(key, in: typist)
            host.send(.blur)
            (host.app, host.document) = (app, Box.sent)
            host.focus()
            AfterReturn.opens(typist, over: Box.sent, "\(field): \(way.rawValue), \(key.name) in another app, no answer")
        }
    }

    @Test(arguments: Box.reads, ["com.example.other", EmptiedUnseenAfterReturnReadsAcceptanceTests.passwordManager])
    func anotherAppIsReadNoMoreForAMessageSentBefore(field: Magic.Field, other: String) throws {
        let typist = try AfterReturn.returned(field)
        let host = typist.host
        host.send(.blur)
        (host.app, host.document) = (other, "a note")
        host.focus()
        let letter: Box.Named = ("a", KeyEvent(keyCode: 0, characters: "a"))
        for (name, key) in AfterReturn.kept + [letter, ("⏎", FakeHost.enter), ("⇥", FakeHost.tab)] {
            let read = host.context(wantedFor: key).read
            #expect(EmptiedUnseenAfterReturnReadsAcceptanceTests.ofTheText.allSatisfy { !read.contains($0.part) },
                    "\(field), \(other): after a message sent in the browser, \(name) reads \(read)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func withAKeyCombinationAReplyGetsKeptTextAndNoSentText(field: Magic.Field, way: Box.Way) async throws {
        try await withInterfaceLanguage("en") {
            for (key, told, gets) in [(nil, Box.sent, false), (Self.right, Box.sent, false), (Self.backspace, "hi ther", true)] as [(Box.Named?, String, Bool)] {
                let rig = try EmptiedUnseenAfterReturnReplyAcceptanceTests.rig(field, .combination)
                rig.type(Box.sent)
                try AfterReturn.handOn(way, in: rig.typist)
                if let key { try AfterReturn.press(key, in: rig.typist) }
                rig.host.document = told
                let request = Reply.reply(rig, "\(field)")
                #expect(request.contains { $0.contains(told) } == gets,
                        "\(field): \(way.rawValue), \(key?.name ?? "no key"), \(told) is told, wanted in the request \(gets): \(request)")
            }
        }
    }
}
