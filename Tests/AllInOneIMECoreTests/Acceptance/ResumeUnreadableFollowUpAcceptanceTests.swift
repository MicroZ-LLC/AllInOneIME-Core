import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ResumeUnreadableFollowUpAcceptanceTests {
    static let followUp = "and what about Orion?"

    private func resumed(in session: ClaudeSessionManager?, language: String) async -> (notices: [String], handedOff: [String]) {
        let inbox = SessionTasksTests.Inbox()
        let tasks = SessionTasks(deliver: inbox.deliver)
        let handedOff = Locked<[String]>(initialState: [])
        tasks.resume(Self.followUp, in: session, settings: { nil }, opened: "Opened Claude Code in Terminal", language: language,
                     with: SessionSendableBox(value: { text in handedOff.withLock { $0.append(text) } }))
        _ = await Timing.eventually { !inbox.updates(counting: tasks).isEmpty }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let notices = inbox.updates(counting: tasks).compactMap { if case let .notice(text) = $0 { text } else { nil } }
        return (notices, handedOff.withLock { $0 })
    }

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

    @Test func theChineseNoticeIsItsOwn() {
        #expect(Egress.unreadableFollowUp(language: "zh-Hans") != Egress.unreadable(language: "zh-Hans"))
        #expect(Egress.unreadableFollowUp(language: "zh-Hans") != Egress.unreadableFollowUp(language: "en"))
    }
}
