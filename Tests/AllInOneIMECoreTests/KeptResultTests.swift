import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct KeptResultTests {
    func inEnglish(_ body: (KRWorld, KRRig) throws -> Void) async throws {
        try await withInterfaceLanguage("en") {
            let world = KRWorld(language: "en")
            try body(world, KRRig(world))
        }
    }

    @Test func aRewriteOfASelectionIsOfferedAtALinesStart() async throws {
        try await inEnglish { _, rig in
            rig.host.document = "this sentence have a error"
            rig.host.selection = 0..<rig.host.document.utf16.count
            rig.answers(["This sentence contains an error."])
            rig.start("@improve more formal", ticket: KRRig.element)
            try rig.finish()
            rig.leaveAndComeBack()
            rig.host.selection = nil
            rig.host.document = ""
            rig.openList()
            #expect(rig.resultRow?.text == "Last @improve · 1 version", "\(rig.texts)")
        }
    }

    @Test func escapeClosesAReopenedReply() async throws {
        try await inEnglish { _, rig in
            rig.replies(["Sure, see you.", "Yes, that works."])
            rig.start("@reply say yes", ticket: KRRig.element)
            try rig.finish()
            rig.leaveAndComeBack()
            rig.openList()
            try rig.reopen()
            rig.host.press(FakeHost.escape)
            #expect(rig.host.panel == nil && !rig.host.composer.isComposing && rig.host.document.isEmpty)
        }
    }

    @Test func aResultClearedWhileOnScreenIsNotKeptAgain() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.store.clear()
            rig.host.press(FakeHost.down)
            #expect(rig.store.isEmpty)
        }
    }

    @Test func aReopenedResultLeftForANewDraftNoLongerCountsAsReopened() async throws {
        try await inEnglish { _, rig in
            try rig.ask()
            rig.leaveAndComeBack()
            rig.openList()
            try rig.reopen()
            rig.host.press(KRRig.delete)
            #expect(!rig.host.composer.showsReopenedResult && rig.host.composer.phase == .drafting)
            #expect(rig.host.composer.originalText == KRRig.original)
        }
    }
}
