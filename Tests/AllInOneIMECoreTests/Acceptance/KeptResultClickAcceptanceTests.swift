import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct KeptResultClickAcceptanceTests {
    static let weChat = "com.tencent.xinWeChat"
    static let caretOnly = FieldTicket(element: nil, caret: 0..<0)

    func inEnglish(app: String, _ body: (KRWorld, KRRig) throws -> Void) async throws {
        try await withInterfaceLanguage("en") {
            let world = KRWorld(language: "en")
            try body(world, KRRig(world, app: app))
        }
    }

    enum Before: String, CaseIterable, Sendable { case onScreen, escaped, blurred, inserted, reopened }

    static func arrange(_ before: Before, _ rig: KRRig) throws {
        try rig.ask(ticket: caretOnly)
        switch before {
        case .onScreen: break
        case .escaped: rig.host.press(FakeHost.escape)
        case .blurred: rig.leaveAndComeBack()
        case .inserted:
            rig.host.type("1")
            rig.host.document = ""
        case .reopened:
            rig.host.press(FakeHost.escape)
            rig.openList(caretOnly)
            try rig.reopen()
        }
        try #require(!rig.store.isEmpty, "the premise: it was kept")
    }

    @Test(arguments: Before.allCases, [weChat, "com.example.editor"])
    func aClickClearsAKeptResultThatHasNoElement(_ before: Before, _ app: String) async throws {
        try await inEnglish(app: app) { _, rig in
            try Self.arrange(before, rig)
            rig.host.send(.pointerDown)
            #expect(rig.store.isEmpty, "a click may have gone to another chat")
            rig.host.document = ""
            rig.host.selection = nil
            rig.leaveAndComeBack()
            let asked = before == .inserted ? FieldTicket(caret: KRRig.versions[0].utf16.count..<KRRig.versions[0].utf16.count) : Self.caretOnly
            rig.openList(asked)
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.openList(Self.caretOnly)
            #expect(rig.resultRow == nil, "\(rig.texts)")
        }
    }

    @Test func aClickAnotherSessionHearsClearsItToo() async throws {
        try await inEnglish(app: Self.weChat) { world, rig in
            try rig.ask(ticket: Self.caretOnly)
            rig.host.press(FakeHost.escape)
            try #require(!rig.store.isEmpty)
            KRRig(world, app: "com.example.browser").host.send(.pointerDown)
            #expect(rig.store.isEmpty)
        }
    }

    @Test func aClickWhileADraftIsKeptClearsItToo() async throws {
        try await inEnglish(app: Self.weChat) { _, rig in
            try rig.ask(ticket: Self.caretOnly)
            rig.host.press(FakeHost.escape)
            rig.openList(Self.caretOnly)
            rig.host.type("q")
            rig.host.send(.blur)
            try #require(rig.session.keepsDraft && !rig.store.isEmpty, "the premise: a draft and a result are kept")
            rig.host.send(.pointerDown)
            #expect(rig.store.isEmpty)
        }
    }

    @Test(arguments: Before.allCases)
    func aResultWithAnElementSurvivesAClickAndOpensOnlyInItsField(_ before: Before) async throws {
        try await inEnglish(app: "com.example.editor") { _, rig in
            try rig.ask(ticket: KRRig.element)
            switch before {
            case .onScreen: break
            case .escaped: rig.host.press(FakeHost.escape)
            case .blurred: rig.leaveAndComeBack()
            case .inserted:
                rig.host.type("1")
                rig.host.document = ""
            case .reopened:
                rig.host.press(FakeHost.escape)
                rig.openList()
                try rig.reopen()
            }
            rig.host.send(.pointerDown)
            #expect(!rig.store.isEmpty)
            rig.host.document = ""
            rig.leaveAndComeBack()
            rig.openList(FieldTicket(element: 2, caret: 0..<0))
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.openList(Self.caretOnly)
            #expect(rig.resultRow == nil, "\(rig.texts)")
            rig.closeList()
            rig.host.send(.pointerDown)
            rig.openList(FieldTicket(element: 1, caret: 7..<7))
            #expect(rig.resultRow?.text == "Last @improve · 3 versions", "\(rig.texts)")
        }
    }
}
