import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenSnippetAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Kind = EmptiedUnseen.Kind
    typealias Reply = EmptiedUnseenReplyAcceptanceTests

    static let clipped = "see you at six"
    static let quoted = "Noted: see you at six"
    static let signed = "Best regards"

    enum EmptyBox: String, CaseIterable, Sendable {
        case messageSent, clickedInto

        func happens(in rig: Rig) {
            rig.accessibility.answer = 0
            switch self {
            case .messageSent:
                rig.type(EmptiedUnseen.sent)
                rig.press(FakeHost.enter)
                rig.host.document = ""
            case .clickedInto:
                rig.typist.rig.clickInTheField()
            }
        }
    }

    static func rig(_ field: Rig.Magic.Field, _ key: Rig.MagicKey, in kind: Kind, _ box: EmptyBox, putting snippet: String = "quote",
                    sourceLocation: SourceLocation = #_sourceLocation) throws -> Rig {
        let rig = try Reply.rig(field, key, in: kind)
        rig.typist.rig.world.config.customCommands = [CustomCommand(name: "quote", type: .snippet, text: "Noted: {clipboard}"),
                                                      CustomCommand(name: "sign", type: .snippet, text: signed)]
        rig.host.send(.configChanged)
        rig.host.clipboard = .text(clipped)
        box.happens(in: rig)
        rig.pressMagicKey()
        try #require(rig.typist.listOpen, "the premise, the box is empty: \(rig.typist.state)", sourceLocation: sourceLocation)
        rig.type(snippet)
        rig.press(FakeHost.enter)
        let text = snippet == "quote" ? quoted : signed
        try #require(rig.host.document == text && rig.typist.rig.idle, "the premise, the snippet is in the box: \(rig.typist.state)",
                     sourceLocation: sourceLocation)
        return rig
    }

    @Test(arguments: [Kind.browser, .webView, .both], EmptyBox.allCases)
    func behindASnippetWithTheClipboardTheMagicKeyTypesItself(_ kind: Kind, _ box: EmptyBox) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                let rig = try Self.rig(field, .character, in: kind, box)
                rig.pressMagicKey()
                #expect(EmptiedUnseen.typedItself(rig.typist, "@", after: Self.quoted), "\(field): \(rig.typist.state)")
            }
        }
    }

    @Test(arguments: [Kind.browser, .webView, .both], EmptyBox.allCases)
    func behindASnippetWithoutTheClipboardTheMagicKeyTypesItself(_ kind: Kind, _ box: EmptyBox) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads {
                let rig = try Self.rig(field, .character, in: kind, box, putting: "sign")
                rig.pressMagicKey()
                #expect(EmptiedUnseen.typedItself(rig.typist, "@", after: Self.signed), "\(field): \(rig.typist.state)")
            }
        }
    }

    @Test(arguments: [Kind.webView, .both], EmptyBox.allCases)
    func inTeamsAReplyGetsTheSnippetWithTheClipboard(_ kind: Kind, _ box: EmptyBox) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads { try Self.expectReplyWithTheSnippet(field, kind, box) }
        }
    }

    @Test(arguments: EmptyBox.allCases)
    func inABrowserAReplyGetsTheSnippetWithTheClipboard(_ box: EmptyBox) async throws {
        try await withInterfaceLanguage("en") {
            for field in EmptiedUnseen.reads { try Self.expectReplyWithTheSnippet(field, .browser, box) }
        }
    }

    static func expectReplyWithTheSnippet(_ field: Rig.Magic.Field, _ kind: Kind, _ box: EmptyBox,
                                          sourceLocation: SourceLocation = #_sourceLocation) throws {
        let rig = try rig(field, .combination, in: kind, box, sourceLocation: sourceLocation)
        let request = Reply.reply(rig, "\(field)", sourceLocation: sourceLocation)
        #expect(request.contains { $0.contains(Reply.fieldTag + "\n" + quoted) }, "\(field): \(request)", sourceLocation: sourceLocation)
        #expect(rig.host.document == quoted, "\(field): \(rig.typist.state)", sourceLocation: sourceLocation)
    }
}
