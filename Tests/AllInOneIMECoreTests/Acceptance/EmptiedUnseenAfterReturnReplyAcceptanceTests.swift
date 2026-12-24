import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenAfterReturnReplyAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Reply = EmptiedUnseenReplyAcceptanceTests
    typealias Way = EmptiedUnseen.Way

    static func rig(_ field: Rig.Magic.Field, _ key: Rig.MagicKey = .character, in kind: EmptiedUnseen.Kind = .browser, there: String = "") throws -> Rig {
        let rig = try Reply.rig(field, key, in: kind, there: there)
        rig.host.accessibilityCaretOffset = nil
        return rig
    }

    static func getsNothing(_ rig: Rig, of text: String, _ said: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let request = Reply.reply(rig, said, sourceLocation: sourceLocation)
        #expect(!request.contains { $0.contains(text) || $0.contains(Reply.fieldTag) }, "\(said): \(request)", sourceLocation: sourceLocation)
    }

    @Test(arguments: EmptiedUnseen.reads, Way.keys)
    func aReplyGetsNoTextThatWasSentWithoutAnyAnswer(field: Rig.Magic.Field, way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for kind in AfterReturn.kinds {
                let typed = try Self.rig(field, in: kind)
                typed.type(EmptiedUnseen.sent)
                try AfterReturn.handOn(way, in: typed.typist)
                Self.getsNothing(typed, of: EmptiedUnseen.sent, "\(field), \(kind.rawValue): typed, \(way.rawValue)")

                let there = try Self.rig(field, in: kind, there: "see you\nat six")
                try AfterReturn.handOn(way, in: there.typist)
                Self.getsNothing(there, of: "see you", "\(field), \(kind.rawValue): text was there, \(way.rawValue)")
            }
        }
    }

    @Test(arguments: EmptiedUnseen.reads)
    func norWhenKeysTheFocusOrALateFieldCameBetween(field: Rig.Magic.Field) async throws {
        try await withInterfaceLanguage("en") {
            for key in AfterReturn.kept {
                let rig = try Self.rig(field)
                rig.type(EmptiedUnseen.sent)
                try AfterReturn.handOn(.enter, in: rig.typist)
                try AfterReturn.press(key, in: rig.typist)
                Self.getsNothing(rig, of: EmptiedUnseen.sent, "\(field): ⏎, \(key.name)")
            }
            let away = try Self.rig(field)
            away.type(EmptiedUnseen.sent)
            try AfterReturn.handOn(.enter, in: away.typist)
            AfterReturn.anotherAppAndBack(away.typist)
            Self.getsNothing(away, of: EmptiedUnseen.sent, "\(field): ⏎, another app")

            let late = try Self.rig(field)
            late.type(EmptiedUnseen.sent)
            late.host.document = "hi ther"
            try AfterReturn.handOn(.enter, in: late.typist)
            late.host.document = EmptiedUnseen.sent
            Self.getsNothing(late, of: "hi ther", "\(field): ⏎ while hi ther is told")
        }
    }

    @Test(arguments: EmptiedUnseen.reads, Rig.MagicKey.allCases)
    func aReplyStillGetsTheLineAboveANewLine(field: Rig.Magic.Field, key: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Self.rig(field, key)
            rig.type(EmptiedUnseen.sent)
            try AfterReturn.handOn(.enter, in: rig.typist)
            rig.host.document = EmptiedUnseen.sent + "\n"
            let request = Reply.reply(rig, "\(field)")
            #expect(request.contains { $0.contains(Reply.fieldTag + "\n" + EmptiedUnseen.sent) }, "\(field): \(request)")
        }
    }

    @Test(arguments: EmptiedUnseen.reads)
    func aReplyGetsWhatIsTypedAfterTheReturn(field: Rig.Magic.Field) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Self.rig(field, .combination)
            rig.type(EmptiedUnseen.sent)
            try AfterReturn.handOn(.enter, in: rig.typist)
            rig.host.document = ""
            rig.type("one more here")
            let request = Reply.reply(rig, "\(field)")
            #expect(request.contains { $0.contains(Reply.fieldTag + "\none more here") }, "\(field): \(request)")
        }
    }
}
