import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AgentTaskReturnTests {
    static let chats: [(window: String, chat: String?)] = [
        ("Ann (DM) - Team - Slack", "Ann"),
        ("* Ann（私信） - Team - 1 个新项目 - Slack", "Ann"),
        ("! general (Channel) - Team - 2 new items - Slack", "general"),
        ("王小明（DM） - Team - Slack", "王小明"),
        ("Ann (Design) (DM) - Team - Slack", "Ann (Design)"),
        ("Threads - Team - Slack", "Threads"),
        ("Slack", nil),
        ("* - Team - Slack", nil),
    ]

    static func place(_ window: String) throws -> AgentPlace {
        try #require(AgentPlace(app: "com.tinyspeck.slackmacgap", place: FieldPlace(window: window, label: "Message")))
    }

    @Test(arguments: chats)
    func theChatIsNamedByTheWindow(window: String, chat: String?) throws {
        #expect(try Self.place(window).chat == chat)
    }

    @Test func theLineSaysWhereTheResultGoes() async throws {
        let (ann, unnamed) = (AgentTaskReturn(to: try Self.place("Ann (DM) - Team - Slack")), AgentTaskReturn(to: try Self.place("Slack")))
        await withInterfaceLanguage("en") {
            #expect(ann.line == "Comes back to \u{201C}Ann\u{201D}" && ann.waiting.line == "Done; waits for you in \u{201C}Ann\u{201D}")
            #expect(unnamed.line == "Comes back to its message box" && unnamed.waiting.line == "Done; waits for you at its message box")
            #expect(AgentTaskReturn.putIn.line == "Back in its message box")
        }
    }

    @Test func tasksThatComeBackAreAGroupOfTheirOwnAboveTheOthers() async throws {
        let back = AgentTaskReturn(to: try Self.place("Ann (DM) - Team - Slack"))
        let sessions = ["a", "b", "c"].enumerated().map { index, id in
            AgentSession(id: id, sessionId: id + "-session", name: id, state: "working", startedAt: Double(100 - index))
        }
        await withInterfaceLanguage("en") {
            let mixed = AgentTaskList.rows(sessions, replies: [:], returns: { ["b": back, "c": .putIn][$0] })
            #expect(mixed.map(\.id) == ["b", "c", "a"])
            let groups = AgentTaskList.groups(mixed)
            #expect(groups.map(\.title) == ["Back to the message box", "Other background tasks"])
            #expect(groups.map { $0.rows.map(\.id) } == [["b", "c"], ["a"]])
            let plain = AgentTaskList.rows(sessions, replies: [:])
            #expect(AgentTaskList.groups(plain) == [AgentTaskList.Group(title: nil, rows: plain)], "no heading for one group")
            #expect(AgentTaskList.groups([]).isEmpty)
            #expect(AgentTaskList.groups(mixed.filter { $0.returns != nil }).map(\.title) == ["Back to the message box"])
        }
    }
}
