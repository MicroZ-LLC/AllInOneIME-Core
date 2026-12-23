import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenReplyAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Kind = EmptiedUnseen.Kind
    typealias Way = EmptiedUnseen.Way

    static let sent = EmptiedUnseen.sent
    static let fieldTag = "<field_before_caret>"

    static func rig(_ field: Rig.Magic.Field, _ key: Rig.MagicKey, in kind: Kind, there: String = "") throws -> Rig {
        let rig = try Rig(field, key, goesOnTelling: false, there: there), app = rig.host.app
        rig.host.session.services.emptiedUnseen = { kind.emptiedUnseen && $0 == app }
        rig.host.session.services.staleAfterBackspace = { kind.staleAfterBackspace && $0 == app }
        return rig
    }

    static func written(_ field: Rig.Magic.Field, _ key: Rig.MagicKey, in kind: Kind, before way: Way) throws -> Rig {
        let rig = try rig(field, key, in: kind, there: way == .focus ? sent : "")
        if way != .focus { rig.type(sent) }
        try #require(rig.host.document == sent && rig.typist.rig.idle, "the premise: \(rig.typist.state)")
        return rig
    }

    static func reply(_ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) -> [String] {
        rig.pressMagicKey()
        #expect(rig.typist.listOpen && rig.selected == nil, "\(note): \(rig.typist.state)", sourceLocation: sourceLocation)
        guard rig.typist.listOpen else { return [] }
        let request = rig.ask("reply say yes")
        #expect(request.contains { $0.contains("say yes") }, "\(note): \(request)", sourceLocation: sourceLocation)
        return request
    }

    @Test(arguments: Rig.MagicKey.allCases, Way.allCases)
    func aReplyGetsNoTextThatThePageHasSent(_ key: Rig.MagicKey, _ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                for kind in key == .combination ? [Kind.browser, .both] : [.browser] {
                    let rig = try Self.written(field, key, in: kind, before: way)
                    rig.accessibility.answer = 0
                    try way.happens(in: rig.typist)
                    try #require(rig.host.document == Self.sent, "the premise, the client goes on telling it: \(rig.typist.state)")
                    let request = Self.reply(rig, "\(field), \(kind)")
                    #expect(!request.contains { $0.contains(Self.sent) || $0.contains(Self.fieldTag) }, "\(field), \(kind): \(request)")
                }
            }
        }
    }

    @Test(arguments: [Int?.none, 8])
    func aReplyGetsTheTextWhereAccessibilityDoesNotFindTheBoxEmpty(_ offset: Int?) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                let rig = try Self.written(field, .combination, in: .browser, before: .enter)
                rig.accessibility.answer = offset
                try Way.enter.happens(in: rig.typist)
                let request = Self.reply(rig, "\(field)")
                #expect(request.contains { $0.contains(Self.fieldTag + "\n" + Self.sent) }, "\(field): \(request)")
            }
        }
    }

    @Test func aReplyGetsTheTextInAnAppThatIsBelieved() async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                let rig = try Self.written(field, .combination, in: .neither, before: .enter)
                rig.accessibility.answer = 0
                try Way.enter.happens(in: rig.typist)
                #expect(rig.accessibility.count == 0, "\(field): nothing is asked")
                let request = Self.reply(rig, "\(field)")
                #expect(request.contains { $0.contains(Self.fieldTag + "\n" + Self.sent) }, "\(field): \(request)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func aReplyGetsTheLineAboveIt(_ key: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                let rig = try Self.rig(field, key, in: .browser, there: Self.sent + "\n")
                let request = Self.reply(rig, "\(field)")
                #expect(request.contains { $0.contains(Self.fieldTag + "\n" + Self.sent) }, "\(field): \(request)")
            }
        }
    }

    @Test func aReplyGetsWhatIsTypedIntoTheEmptiedBox() async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                let rig = try Self.written(field, .combination, in: .browser, before: .enter)
                rig.accessibility.answer = 0
                try Way.enter.happens(in: rig.typist)
                rig.host.document = ""
                rig.type("one more thing")
                let request = Self.reply(rig, "\(field)")
                #expect(request.contains { $0.contains(Self.fieldTag + "\none more thing") }, "\(field): \(request)")
                #expect(!request.contains { $0.contains(Self.sent) }, "\(field): \(request)")
            }
        }
    }
}
