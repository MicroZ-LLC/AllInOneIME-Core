import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenAfterReturnOptionReplyAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Box = EmptiedUnseen

    static let down = ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 1)
    static let up = ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 1.1)

    private func rig(_ field: Rig.Magic.Field, _ key: Rig.MagicKey, in kind: Box.Kind) throws -> Rig {
        let rig = try Rig(field, key, goesOnTelling: false, actionKey: .optionTap), app = rig.host.app
        rig.host.session.services.emptiedUnseen = { kind.emptiedUnseen && $0 == app }
        rig.host.accessibilityCaretOffset = nil
        rig.type(Box.sent)
        try #require(rig.host.document == Box.sent && rig.typist.rig.idle, "the premise: \(rig.typist.state)")
        return rig
    }

    private func wanted(for change: ModifierChange, in host: FakeHost) -> FieldContext {
        let full = host.context
        var told = FieldContext(read: .secure, field: FieldInfo(app: host.app))
        while true {
            let missing = host.inInterface { host.session.fieldWants(forModifiers: change, given: told) }.subtracting(told.read)
            if missing.isEmpty { return told }
            told.read.formUnion(missing)
            if missing.contains(.selectedRange) { told.selectedRange = full.selectedRange }
            if missing.contains(.beforeCaret) { told.beforeCaret = full.beforeCaret }
            if missing.contains(.text) { told.text = full.text }
        }
    }

    private func replyByOption(_ rig: Rig, _ said: String) throws -> [String] {
        rig.pressMagicKey()
        try #require(rig.typist.listOpen, "\(said): the list wanted: \(rig.typist.state)")
        rig.type("reply say yes")
        for change in [Self.down, Self.up] { rig.host.send(.modifiers(change, wanted(for: change, in: rig.host))) }
        let request = rig.firstRequest()
        #expect(request.contains { $0.contains("say yes") }, "\(said), ⌥ alone sends the request: \(request), \(rig.typist.state)")
        return request
    }

    @Test(arguments: Box.reads, Rig.MagicKey.allCases)
    func aReplyRunByOptionAloneGetsNoSentText(field: Rig.Magic.Field, key: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for way in Box.Way.keys {
                let rig = try rig(field, key, in: .browser)
                try AfterReturn.handOn(way, in: rig.typist)
                let said = "\(field), \(key): \(way.rawValue), no answer"
                let request = try replyByOption(rig, said)
                #expect(!request.contains { $0.contains(Box.sent) || $0.contains(EmptiedUnseenReplyAcceptanceTests.fieldTag) }, "\(said): \(request)")
            }
        }
    }

    @Test(arguments: Box.reads)
    func itStillGetsTextThatWasNotSent(field: Rig.Magic.Field) async throws {
        try await withInterfaceLanguage("en") {
            for kind in [Box.Kind.browser, .neither] {
                let rig = try rig(field, .combination, in: kind)
                if kind == .neither { try AfterReturn.handOn(.enter, in: rig.typist) }
                let request = try replyByOption(rig, "\(field), \(kind.rawValue)")
                #expect(request.contains { $0.contains(EmptiedUnseenReplyAcceptanceTests.fieldTag + "\n" + Box.sent) }, "\(field), \(kind.rawValue): \(request)")
            }
        }
    }
}
