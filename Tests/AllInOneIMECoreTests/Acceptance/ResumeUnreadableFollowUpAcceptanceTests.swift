import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The backstop of a resumed Claude session's follow-up says the follow-up was lost (0.7.9, "teams-at-ax", pass B, item 6c of
// DESIGN.md; review-29.md bullet 3). Acceptance tests written by an author other than the fix's (AGENTS.md rule 11).
//
// `Composer.resumeSession` checks that the settings are readable, then finishes the conversation and emits the follow-up as
// typed (`Effect.continueClaudeSession`); `SessionTasks.resume` reads the settings again off the key's thread. If they stopped
// parsing between the two (an edit under way), nothing is sent (correct, fails closed) but the user's text is gone, and the
// notice was the generic `Egress.unreadable` ("nothing was sent"), which does not say so. Decided: the notice says the
// follow-up itself was not sent and has to be typed again, a new `Egress.unreadableFollowUp(language:)`; the generic
// `Egress.unreadable(language:)` stays for the other callers.
//
// The test drives `SessionTasks.resume` as the session does (`InputSession.resumeSession`): the settings read at the key
// (the composer let it through) are unreadable (nil) when the task checks. Expected: one notice, equal to
// `Egress.unreadableFollowUp(language:)`, different from `Egress.unreadable(language:)`; nothing handed off.
// Assumed wording (English, any case; the implementer may word the rest as the UI's own word for a follow-up): it contains
// "follow-up" and "type it again" (the zh text of the design: "后续问题没有发出去，请重新输入": it says 没有发出去 and 重新输入).
@Suite(.serialized)
struct ResumeUnreadableFollowUpAcceptanceTests {
    static let followUp = "and what about Orion?"

    /// The notices `tasks` delivered, and what was handed off, once `resume` is done.
    private func resumed(in session: ClaudeSessionManager?, language: String) async -> (notices: [String], handedOff: [String]) {
        let inbox = SessionTasksTests.Inbox()
        let tasks = SessionTasks(deliver: inbox.deliver)
        let handedOff = Locked<[String]>(initialState: [])
        tasks.resume(Self.followUp, in: session, settings: { nil }, opened: "Opened Claude Code in Terminal", language: language,
                     with: SessionSendableBox(value: { text in handedOff.withLock { $0.append(text) } }))
        _ = await Timing.eventually { !inbox.updates(counting: tasks).isEmpty }
        // A moment more: a second notice or a hand-off after the first would be a failure too.
        try? await Task.sleep(nanoseconds: 100_000_000)
        let notices = inbox.updates(counting: tasks).compactMap { if case let .notice(text) = $0 { text } else { nil } }
        return (notices, handedOff.withLock { $0 })
    }

    /// With the session's own hiding (a `ClaudeSessionManager`) and without (the composer alone): the same notice.
    private func sessions() -> [(name: String, session: ClaudeSessionManager?, folder: URL?)] {
        let folder = TestScratch.temporary("resume-unreadable-\(UUID().uuidString)")
        let manager = ClaudeSessionManager(launcher: FakeClaude(), store: ClaudeSessionStore(directory: folder), userSettings: { nil })
        return [("no session", nil, nil), ("a session", manager, folder)]
    }

    @Test func theNoticeSaysTheFollowUpWasNotSent() async throws {
        for (name, session, folder) in sessions() {
            defer {
                session?.stop()
                folder.map { try? FileManager.default.removeItem(at: $0) }
            }
            let (notices, handedOff) = await resumed(in: session, language: "en")
            #expect(handedOff.isEmpty, "\(name): handed on with the settings unreadable: \(handedOff)")
            #expect(notices == [Egress.unreadableFollowUp(language: "en")], "\(name): the notices were \(notices)")
            #expect(Egress.unreadableFollowUp(language: "en") != Egress.unreadable(language: "en"),
                    "\(name): the follow-up's notice is the generic one")
        }
    }

    @Test func theEnglishNoticeSaysToTypeItAgain() {
        let text = Egress.unreadableFollowUp(language: "en").lowercased()
        #expect(text.contains("follow-up") && text.contains("type it again"), "\(text)")
    }

    /// Chinese too: a text of its own, not the generic one.
    @Test func theChineseNoticeIsItsOwn() {
        #expect(Egress.unreadableFollowUp(language: "zh-Hans") != Egress.unreadable(language: "zh-Hans"))
        #expect(Egress.unreadableFollowUp(language: "zh-Hans") != Egress.unreadableFollowUp(language: "en"))
    }
}
