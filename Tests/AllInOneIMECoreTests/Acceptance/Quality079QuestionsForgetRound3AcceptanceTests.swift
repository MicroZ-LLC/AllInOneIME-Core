import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsForgetRound3AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    static let secret = R1.secret
    static let lastAsked = "Asked just before the switch-off"

    final class QueueGate: @unchecked Sendable {
        private let reached = DispatchSemaphore(value: 0)
        private let go = DispatchSemaphore(value: 0)

        init() {
            let (reached, go) = (reached, go)
            QuestionHistory.fileQueue.async {
                reached.signal()
                _ = go.wait(timeout: .now() + 60)
            }
        }

        func waitReached() -> Bool { reached.wait(timeout: .now() + 30) == .success }
        func open() { go.signal() }
    }

    static func data(_ url: URL) -> Data? { try? Data(contentsOf: url) }

    static func questions(_ data: Data?) -> [String] {
        data.flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    static func run(_ mac: ProbeMac, at date: Date) -> (report: ICloudSyncEngine.Report, commits: [ICloudSyncEngine.QuestionsCommit]) {
        var engine = mac.engine
        engine.now = { date }
        var commits: [ICloudSyncEngine.QuestionsCommit] = []
        engine.beforeQuestionsCommit = { commits.append($0) }
        let report = engine.run()
        return (report, commits)
    }

    enum Older: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case clear
        case earlierSwitchOff
        var testDescription: String { rawValue }
    }

    enum Point: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case afterOlderWrites
        case afterMark
        case afterOwnClear
        var testDescription: String { rawValue }
    }

    @Test(arguments: Older.allCases, Point.allCases)
    func writesQueuedBeforeTheSwitchOffDoNotEndIt(_ older: Older, _ point: Point) throws {
        let m = R1.macs("r3-a-\(older)-\(point)")
        let url = m.a.engine.questionsURL
        var gates = [QueueGate()]
        defer {
            for gate in gates { gate.open() }
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(m.world) {}
        }
        switch older {
        case .clear:
            m.a.engine.recordQuestionsClear(at: pt(6.2))
            QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
        case .earlierSwitchOff:
            m.a.engine.forgetQuestionsSeen()
            QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
            R1.save(m.a, false, at: pt(6.2))
            R1.save(m.a, true, at: pt(6.25))
        }
        let asked = QuestionHistory.Entry(question: Self.lastAsked, answer: "an answer", date: pt(6.3))
        QuestionHistory.updateLater(at: url) { $0.record(asked) }
        let afterOlder = QueueGate()
        m.a.engine.forgetQuestionsSeen()
        let afterMark = QueueGate()
        QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
        let afterOwnClear = QueueGate()
        gates += [afterOlder, afterMark, afterOwnClear]

        let icloudBefore = R1.icloudData(m.drive)
        var window: (fileBefore: Data?, fileAfter: Data?, icloudAfter: Data?, commits: [String], outcome: String)?
        gates[0].open()
        for (stop, gate) in [(Point.afterOlderWrites, afterOlder), (.afterMark, afterMark), (.afterOwnClear, afterOwnClear)] {
            try #require(gate.waitReached(), "setup: the questions' file queue never came to \(stop)")
            if stop == point {
                let fileBefore = Self.data(url)
                let expected = point == .afterOwnClear ? [] : [Self.lastAsked]
                try #require(Self.questions(fileBefore) == expected, "setup: A's file at \(point): \(Self.questions(fileBefore))")
                let (report, commits) = Self.run(m.a, at: pt(7))
                window = (fileBefore, Self.data(url), R1.icloudData(m.drive), commits.map { "\($0)" }, "\(report.outcome)")
            }
            gate.open()
        }
        QuestionHistory.fileQueue.sync {}
        let w = try #require(window)
        #expect(w.fileAfter == w.fileBefore,
                "\(point): the run wrote A's questions file before the switch-off was done: \(Self.questions(w.fileAfter)) (commits tried: \(w.commits), \(w.outcome))")
        #expect(w.icloudAfter == icloudBefore,
                "\(point): the run changed iCloud's questions before the switch-off was done: \(Self.questions(w.icloudAfter)) (commits tried: \(w.commits), \(w.outcome))")
        #expect(!Self.questions(w.icloudAfter).contains(Self.lastAsked), "\(point): a question asked before the switch-off went up")

        R1.save(m.a, false, at: pt(7.5))
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        #expect(m.a.questions.isEmpty, "Remember off; A's file has \(m.a.questions)")
        for (mac, list) in [("iCloud", R1.icloudQuestions(m.drive)), ("B", m.b.questions)] {
            #expect(!list.contains(Self.lastAsked) && !list.contains(Self.secret), "\(mac) has a question A had before the switch-off: \(list)")
        }
        R1.save(m.a, true, at: pt(10))
        m.a.ask("Asked after on", at: pt(10.5))
        m.a.sync(at: pt(11)); m.b.sync(at: pt(12)); m.b.sync(at: pt(12.5)); m.a.sync(at: pt(13))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(list.contains("Asked after on"), "\(mac): Remember on again, the question asked after is missing: \(list)")
            #expect(!list.contains(Self.lastAsked) && !list.contains(Self.secret), "\(mac): a question from before the switch-off is back: \(list)")
        }
    }

    enum Toggle: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case settled
        case queueBusy
        var testDescription: String { rawValue }
    }

    static func offThenOn(_ mac: ProbeMac, _ toggle: Toggle, at minute: Double) {
        let busy = toggle == .queueBusy ? QueueGate() : nil
        defer { busy?.open() }
        mac.engine.forgetQuestionsSeen()
        QuestionHistory.updateLater(at: mac.engine.questionsURL) { $0 = QuestionHistory() }
        R1.save(mac, false, at: pt(minute))
        if toggle == .settled { QuestionHistory.fileQueue.sync {} }
        R1.save(mac, true, at: pt(minute + 0.1))
        busy?.open()
        QuestionHistory.fileQueue.sync {}
    }

    @Test(arguments: Toggle.allCases)
    func rememberOffThenOnAgainSyncsAtTheNextRunWithNoQuestionAsked(_ toggle: Toggle) throws {
        let m = R1.macs("r3-b-\(toggle)")
        Self.offThenOn(m.a, toggle, at: 6.5)
        try #require(m.a.questions.isEmpty && m.a.config.rememberQuestions, "setup: A after off and on: \(m.a.questions)")
        let icloud = R1.icloudQuestions(m.drive)
        try #require(icloud == ["Asked on B", "Shared one"], "setup: iCloud: \(icloud)")
        let (report, commits) = Self.run(m.a, at: pt(7))
        #expect(m.a.questions == icloud,
                "Remember on again, A's run didn't bring iCloud's questions back: A has \(m.a.questions) (commits tried: \(commits), \(report.outcome))")
        #expect(!m.a.questions.contains(Self.secret), "A's question from before the switch-off is back: \(m.a.questions)")
        m.b.sync(at: pt(7.5))
        #expect(m.b.questions == icloud, "B: \(m.b.questions)")
        withExtendedLifetime(m.world) {}
    }

    @Test func aClearMadeBeforeRememberWentOffAndOnAgainGoesUpAtTheNextRun() throws {
        let m = R1.macs("r3-b-clear")
        m.a.sync(at: pt(7)); m.b.sync(at: pt(7.5))
        try #require(Set(m.b.questions) == [Self.secret, "Asked on B", "Shared one"], "setup: B: \(m.b.questions)")
        m.a.engine.recordQuestionsClear(at: pt(8))
        QuestionHistory.updateLater(at: m.a.engine.questionsURL) { $0 = QuestionHistory() }
        QuestionHistory.fileQueue.sync {}
        let after = "Asked on B after the Clear"
        m.b.ask(after, at: pt(8.1)); m.b.sync(at: pt(8.2))
        Self.offThenOn(m.a, .settled, at: 8.5)
        let before = R1.icloudData(m.drive)
        let (report, commits) = Self.run(m.a, at: pt(9))
        let up = R1.icloudData(m.drive)
        #expect(up != before, "Remember on again, A's run put nothing up (commits tried: \(commits), \(report.outcome))")
        let decoded = up.flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(decoded?.cleared == pt(8), "iCloud's Clear: \(String(describing: decoded?.cleared))")
        #expect(Self.questions(up) == [after], "iCloud: \(Self.questions(up))")
        #expect(m.a.questions == [after], "A: \(m.a.questions)")
        m.b.sync(at: pt(9.5))
        #expect(m.b.questions == [after], "B: \(m.b.questions)")
        withExtendedLifetime(m.world) {}
    }

    enum Then: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case onAgain
        case onAgainAndAsked
        case runOffThenOn
        var testDescription: String { rawValue }
    }

    @Test(arguments: Then.allCases)
    func aRunWithNothingToCommitBeforeTheSwitchOffsClearMakesNoSharedClear(_ then: Then) throws {
        let m = R1.macs("r3-c-\(then)")
        let url = m.a.engine.questionsURL
        m.a.sync(at: pt(7)); m.b.sync(at: pt(7.5)); m.a.sync(at: pt(7.7))
        let all: Set<String> = [Self.secret, "Asked on B", "Shared one"]
        try #require(Set(m.a.questions) == all && Set(m.b.questions) == all, "setup: A \(m.a.questions), B \(m.b.questions)")
        m.a.engine.forgetQuestionsSeen()
        let beforeClear = QueueGate()
        defer {
            beforeClear.open()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(m.world) {}
        }
        QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
        try #require(beforeClear.waitReached(), "setup: the questions' file queue never came to the clear")
        let (noOp, commits) = Self.run(m.a, at: pt(8))
        try #require(commits.isEmpty && Set(m.a.questions) == all,
                     "setup: the run before the clear had something to commit: \(commits), A \(m.a.questions) (\(noOp.outcome))")
        beforeClear.open()
        QuestionHistory.fileQueue.sync {}
        R1.save(m.a, false, at: pt(8.2))
        switch then {
        case .onAgain:
            R1.save(m.a, true, at: pt(8.4))
        case .onAgainAndAsked:
            R1.save(m.a, true, at: pt(8.4))
            m.a.ask("Asked after on", at: pt(8.6))
        case .runOffThenOn:
            m.a.sync(at: pt(8.3))
            R1.save(m.a, true, at: pt(8.4))
        }
        let (report, _) = Self.run(m.a, at: pt(9))
        m.b.sync(at: pt(9.5)); m.a.sync(at: pt(10)); m.b.sync(at: pt(10.5))
        let icloud = R1.icloudData(m.drive).flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(icloud?.cleared == nil,
                "A's switch-off went up as a Clear dated \(String(describing: icloud?.cleared)): iCloud has \(Self.questions(R1.icloudData(m.drive))) (\(report.outcome))")
        #expect(m.a.state.questionsCleared == nil, "A's record took the switch-off for a Clear: \(String(describing: m.a.state.questionsCleared))")
        #expect(all.isSubset(of: Set(m.b.questions)), "B lost questions to A's switch-off: \(m.b.questions)")
        if then != .onAgain {
            #expect(all.isSubset(of: Set(m.a.questions)), "Remember on again, iCloud's questions didn't come back to A: \(m.a.questions)")
        }
        if then == .onAgainAndAsked {
            #expect(m.b.questions.contains("Asked after on"), "B didn't get the question asked after the switch-on: \(m.b.questions)")
        }
    }
}
