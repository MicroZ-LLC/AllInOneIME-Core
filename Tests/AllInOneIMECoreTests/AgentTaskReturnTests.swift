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
            #expect(ann.putIn.line == "Back in \u{201C}Ann\u{201D}" && unnamed.putIn.line == "Back in its message box")
            #expect(AgentTaskReturn.putIn.line == "Back in its message box", "after a restart the chat's name is gone")
        }
    }

    static let dm = AgentPane.chat("D024BE91L", in: "T024BE7LD")
    static let dmLink = "slack://channel?team=T024BE7LD&id=D024BE91L"
    static let links: [(pane: AgentPane, link: String?)] = [
        (dm, dmLink),
        (.thread("C024BE91L-1766690000.000100", in: "T024BE7LD"),
         "slack://channel?team=T024BE7LD&id=C024BE91L&message=1766690000.000100&thread_ts=1766690000.000100"),
        (.unknown, nil),
    ]

    @Test(arguments: links)
    func aChatHasALinkThatSurvivesARestart(pane: AgentPane, link: String?) throws {
        #expect(pane.link?.absoluteString == link)
        #expect(try JSONDecoder().decode(AgentPane.self, from: JSONEncoder().encode(pane)) == pane)
    }

    @Test(arguments: ["", "D024BE91L", "T024BE7LD/", "T024BE7LD/D024BE91L/x", "T024BE7LD/D024BE91L&x=1", "team/D024BE91L", "T024BE7LD/C024BE91L-1"])
    func savedTextThatIsNoChatOpensNothing(saved: String) throws {
        #expect(try JSONDecoder().decode(AgentPane.self, from: JSONEncoder().encode(saved)) == .unknown)
    }

    @Test func aTaskGoesBackToWhereItWasAskedUnlessClaudeWaitsForAnAnswer() {
        let sessions = [("a", "working"), ("b", "done"), ("c", "blocked"), ("d", "done")].map { id, state in
            AgentSession(id: id, sessionId: id + "-session", name: id, state: state)
        }
        let rows = AgentTaskList.rows(sessions, replies: [:], askedIn: { $0 == "d" ? nil : "com.apple.Notes" })
        #expect(Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.goesBack) }) == ["a": true, "b": true, "c": false, "d": false])
        let listed = SessionTasks.agentRows(sessions.map { ($0, nil) }, spots: ["a", "b", "c"])
        #expect(listed.map(\.path) == ["c", "a", "b", "d"].map { SearchResult.agentPrefix + $0 })
        #expect(listed.map(\.goesBack) == [false, true, true, false], "@tasks and the panel lead to the same place")
    }

    @Test func claudeAloneRunsInTheBackgroundAndOnlyWhenItMay() {
        var config = Config.default
        #expect(config.agentRunsInBackground)
        config.agent = .gemini
        #expect(!config.agentRunsInBackground)
        (config.agent, config.claudeInBackground) = (.claude, false)
        #expect(!config.agentRunsInBackground)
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

    @Test func aTaskThatWaitsForAnAnswerIsFirstInItsGroupThenTheOnesAtWork() {
        let states = ["done", "blocked", "working", "failed", "blocked", "working", "done", "blocked", "working"]
        let sessions = states.enumerated().map { index, state in
            AgentSession(id: "\(index)", sessionId: "\(index)-session", name: "\(index)", state: state, startedAt: Double(100 - index))
        }
        let returns = Dictionary(uniqueKeysWithValues: ["6", "7", "8"].map { ($0, AgentTaskReturn.putIn) })
        let expected = ["7", "8", "6", "1", "4", "2", "5", "0", "3"]
        #expect(AgentTaskList.rows(sessions.reversed(), replies: [:], returns: { returns[$0] }).map(\.id) == expected)
        #expect(SessionTasks.agentRows(sessions.map { ($0, nil) }, returns: returns).map(\.path) == expected.map { SearchResult.agentPrefix + $0 })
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
            #expect(plain.first?.emptyLine(agentRunsInBackground: true) == "Use @agent in a Slack message box, and its result goes back there")
            #expect(plain.first?.emptyLine(agentRunsInBackground: false) == "None right now", "opened in Terminal, no result comes back")
            let allReturn = AgentTaskList.groups(Self.rows(returning: 2, others: 0))
            #expect(allReturn.map(\.rows.count) == [2, 0] && allReturn.last?.emptyLine(agentRunsInBackground: true) == "None right now")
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
