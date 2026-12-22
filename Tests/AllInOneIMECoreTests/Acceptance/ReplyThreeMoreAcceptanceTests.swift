import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyThreeMoreAcceptanceTests {
    typealias Rig = TagOnlyAnswerAcceptanceTests.Rig
    typealias Backend = TagOnlyAnswerAcceptanceTests.Backend

    static let message = "Are we still on for lunch tomorrow?"
    static let commandR = k("r", mods: .command)

    static func replies(_ word: String) -> [String] { (1...3).map { "\(word) reply \($0)." } }
    static func answer(_ word: String) -> String { ReplyMarksAcceptanceTests.marked(replies(word)) }

    static func rows(_ rig: Rig) -> [String] { rig.host.composer.choices.filter { $0.kind == .answer }.map(\.text) }

    static func expect(_ rig: Rig, shows word: String, requests: Int, _ step: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let answered = rig.settle { !rig.answering && !rows(rig).isEmpty }
        #expect(answered && rows(rig) == replies(word), "\(step): \(rows(rig)), \(rig.panelText)", sourceLocation: sourceLocation)
        #expect(rig.requests == requests, "\(step): \(rig.requests) requests", sourceLocation: sourceLocation)
    }

    static func runReply(_ rig: Rig, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try #require(rig.reply(to: message), "the premise: the message attached: \(rig.panelText)", sourceLocation: sourceLocation)
    }

    static func closePanel(_ rig: Rig, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for _ in 0..<8 where rig.host.panel != nil { rig.host.press(FakeHost.escape) }
        rig.host.releaseKeptDraft()
        try #require(rig.host.panel == nil && rig.host.document.isEmpty, "the premise: the panel closed: \(rig.panelText)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Backend.allCases)
    func threeMoreAfterTheSameReplyRunsAgainAsksTheModel(_ backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.answer("First"), Self.answer("Second"), Self.answer("Third"))
            try Self.runReply(rig)
            Self.expect(rig, shows: "First", requests: 1, "the first run")
            rig.host.press(Self.commandR)
            Self.expect(rig, shows: "Second", requests: 2, "three more")
            try Self.closePanel(rig)
            try Self.runReply(rig)
            Self.expect(rig, shows: "First", requests: 2, "the same reply again comes from the cache")
            rig.host.press(Self.commandR)
            Self.expect(rig, shows: "Third", requests: 3, "three more, again")
        }
    }

    @Test(arguments: Backend.allCases)
    func threeMoreAfterEscapeBroughtTheEarlierRepliesBackAsksTheModel(_ backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.answer("First"), Self.answer("Second"), Self.answer("Third"), Self.answer("Fourth"))
            try Self.runReply(rig)
            Self.expect(rig, shows: "First", requests: 1, "the first run")
            rig.host.press(Self.commandR)
            Self.expect(rig, shows: "Second", requests: 2, "three more")
            rig.host.press(FakeHost.escape)
            Self.expect(rig, shows: "First", requests: 2, "Esc brings the earlier replies back")
            rig.host.press(Self.commandR)
            Self.expect(rig, shows: "Third", requests: 3, "three more, again")
            rig.host.press(Self.commandR)
            Self.expect(rig, shows: "Fourth", requests: 4, "three more than those")
        }
    }

    @Test(arguments: Backend.allCases)
    func aTypedRefinementOfTheSameReplyStillComesFromTheCache(_ backend: Backend) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(backend)
            rig.script(Self.answer("First"), Self.answer("Short"), Self.answer("Third"))
            for run in ["the first run", "the second run"] {
                try Self.runReply(rig)
                Self.expect(rig, shows: "First", requests: run == "the first run" ? 1 : 2, run)
                rig.host.type("shorter")
                rig.host.press(acceptanceShiftReturn)
                Self.expect(rig, shows: "Short", requests: 2, "shorter, \(run)")
                try Self.closePanel(rig)
            }
        }
    }
}
