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
        }
    }

    static func rows(returning: Int, others: Int) -> [AgentTaskRow] {
        (0..<returning).map { AgentTaskRow(id: "r\($0)", title: "Reply \($0)", progress: .done, started: nil, reply: nil, returns: .putIn) }
            + (0..<others).map { AgentTaskRow(id: "o\($0)", title: "Build \($0)", progress: .working, started: nil, reply: nil) }
    }

    @Test func bothGroupsAreThereEvenWhenOneIsEmpty() async {
        await withInterfaceLanguage("en") {
            let plain = AgentTaskList.groups(Self.rows(returning: 0, others: 6))
            #expect(plain.map(\.title) == ["Back to the message box", "Other background tasks"])
            #expect(plain.map(\.rows.count) == [0, 6])
            #expect(plain.map(\.heading) == ["Back to the message box", "Other background tasks · 6"], "one row is out of sight")
            #expect(plain.first?.emptyLine == "Use @agent in a Slack message box, and its result goes back there")
            let allReturn = AgentTaskList.groups(Self.rows(returning: 2, others: 0))
            #expect(allReturn.map(\.rows.count) == [2, 0] && allReturn.last?.emptyLine == "None right now")
            #expect(AgentTaskList.groups([]).isEmpty, "no task at all: the panel's own line says how to start one")
        }
    }

    @Test(arguments: [(0, 0, 0, 0), (1, 1, 1, 1), (0, 9, 0, 5), (9, 0, 5, 0), (8, 1, 4, 1), (8, 3, 2, 3), (8, 9, 2, 3), (1, 9, 1, 4)])
    func manyTasksOfOneKindLeaveRoomForTheOther(returning: Int, others: Int, returningShown: Int, othersShown: Int) {
        let groups = AgentTaskList.groups(Self.rows(returning: returning, others: others))
        #expect(groups.map(\.shown) == (returning + others == 0 ? [] : [returningShown, othersShown]))
    }

    @Test func aSearchShowsOnlyTheGroupsWithAMatch() {
        let rows = Self.rows(returning: 2, others: 7)
        #expect(AgentTaskList.groups(rows, matching: "build").map(\.kind) == [.others])
        #expect(AgentTaskList.groups(rows, matching: "reply 1").map { $0.rows.map(\.id) } == [["r1"]])
        #expect(AgentTaskList.groups(rows, matching: "nothing").isEmpty)
        #expect(AgentTaskList.groups(Self.rows(returning: 0, others: 6), matching: "build").map(\.kind) == [.others], "every task matches")
        #expect(AgentTaskList.groups(rows, matching: " ").map(\.kind) == [.returning, .others])
    }
}
