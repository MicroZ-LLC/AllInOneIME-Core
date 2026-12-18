import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9, round 3 (the independent review of pull request #16 at e7c85ec, findings 1 and 2,
/// and the maintainer's rule for them). "Remember recent questions" turned off:
///
/// - Once `forgetQuestionsSeen()` has returned, no sync run in this process writes this Mac's questions file or puts
///   anything of the questions up to iCloud until the switch-off's own clear and the switch's save are done, whatever
///   writes were queued on the questions' file queue before it. A write queued before the switch-off (a Clear, a question
///   saved, an earlier switch-off's clear) never ends it (finding 1).
/// - Turned on again once the clear and the save are done, the sync works at the next run, with no new question asked:
///   iCloud's questions come back, and what this Mac has to put up goes up (finding 2).
/// - Kept from the earlier rounds: a run with nothing to commit never turns the switch-off's deletion into a Clear that
///   the other Macs apply.
///
/// The questions' file queue (`QuestionHistory.fileQueue`: where the shell queues a Clear, a question it records and the
/// switch-off's own clear, and where `forgetQuestionsSeen` queues its mark) is held and let go step by step by gates the
/// test queues there (`QueueGate`): the order is the test's, no timing. Every wait is for its event, bounded only so that
/// a broken run fails instead of hanging; every gate is opened on the way out. Through the sync review's rig
/// (`ProbeWorld`, `ProbeMac`) and round 1's Macs (`Quality079QuestionsForgetAcceptanceTests.macs`).
@Suite(.serialized)
struct Quality079QuestionsForgetRound3AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    static let secret = R1.secret
    /// Asked on A just before Remember was turned off: its save is still queued, behind an older Clear, at the switch-off.
    static let lastAsked = "Asked just before the switch-off"

    /// A point on the questions' file queue: what is queued after it waits until `open()`. Opened more than once, or
    /// never (it lets go by itself after 60 s, so that a failed test never holds the queue for good): harmless.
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

        /// Whether the queue came to the gate (all that was queued before it done) within 30 s.
        func waitReached() -> Bool { reached.wait(timeout: .now() + 30) == .success }
        func open() { go.signal() }
    }

    static func data(_ url: URL) -> Data? { try? Data(contentsOf: url) }

    static func questions(_ data: Data?) -> [String] {
        data.flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    /// `mac`'s run at `date`, with the commits of the questions it came to (`beforeQuestionsCommit`: before each one's
    /// checks, so tried, not necessarily made).
    static func run(_ mac: ProbeMac, at date: Date) -> (report: ICloudSyncEngine.Report, commits: [ICloudSyncEngine.QuestionsCommit]) {
        var engine = mac.engine
        engine.now = { date }
        var commits: [ICloudSyncEngine.QuestionsCommit] = []
        engine.beforeQuestionsCommit = { commits.append($0) }
        let report = engine.run()
        return (report, commits)
    }

    // MARK: (a) Writes queued before the switch-off do not end it (finding 1)

    /// What was queued on the file queue, behind a busy queue, before Remember was turned off: an older Clear, then the
    /// save of `lastAsked`.
    enum Older: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// "Clear" in Settings (recorded for the sync at once, the file's clear queued), then a question asked.
        case clear
        /// An earlier switch-off (its mark and its clear queued, the switch saved off), turned on again at once, then a
        /// question asked: the older Clear is that switch-off's own.
        case earlierSwitchOff
        var testDescription: String { rawValue }
    }

    /// Where on the queue A's sync run comes, the switch not saved off yet.
    enum Point: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The older Clear and the older save done; the switch-off's mark not written yet.
        case afterOlderWrites
        /// Its mark written; its own clear not yet.
        case afterMark
        /// Its own clear done (A's file without a question).
        case afterOwnClear
        var testDescription: String { rawValue }
    }

    /// The queue busy (as while a commit holds the questions' lock); on it, in this order: the older writes (`older`),
    /// then `forgetQuestionsSeen()` returns (its mark queued), then the switch-off's own clear, as the shell queues it. The
    /// queue goes on up to `point`, where A's run comes; the switch is saved off only after the queue is done. That run
    /// writes nothing into A's file and puts nothing up; nor does any later run, B never gets `lastAsked` (nor the secret,
    /// never in iCloud), and turned on again with a new question, the new one syncs and neither of those comes back.
    @Test(arguments: Older.allCases, Point.allCases)
    func writesQueuedBeforeTheSwitchOffDoNotEndIt(_ older: Older, _ point: Point) throws {
        // Fails today, every case: `QuestionsSwitchOff.written` (QuestionsSwitchOff.swift:45-46) takes any write of no
        // question, from whatever was queued, for the switch-off's clear (`.begun` -> `.cleared`), and any write of a
        // question after that for Remember on again (ended). The older Clear and the older save, run after
        // `forgetQuestionsSeen` began the switch-off, end it. A's run then finds no switch-off, the config still on and
        // the file as it read it: at `afterOlderWrites` and `afterMark` it puts `lastAsked` up (`earlierSwitchOff`: and
        // writes iCloud's questions into A's file); at `afterOwnClear` it writes iCloud's questions into A's cleared file
        // (`earlierSwitchOff`, which stay there with Remember off) or puts the Clear up (`clear`). At the first two points
        // B then gets `lastAsked`, and it comes back to A once Remember is on again.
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
        m.a.engine.forgetQuestionsSeen()  // Remember turned off: from here on no run writes or uploads
        let afterMark = QueueGate()
        QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }  // its own clear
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

        // The switch saved off: the switch-off done.
        R1.save(m.a, false, at: pt(7.5))
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        #expect(m.a.questions.isEmpty, "Remember off; A's file has \(m.a.questions)")
        for (mac, list) in [("iCloud", R1.icloudQuestions(m.drive)), ("B", m.b.questions)] {
            #expect(!list.contains(Self.lastAsked) && !list.contains(Self.secret), "\(mac) has a question A had before the switch-off: \(list)")
        }
        // On again, a new question: it syncs, and none from before the switch-off comes back.
        R1.save(m.a, true, at: pt(10))
        m.a.ask("Asked after on", at: pt(10.5))
        m.a.sync(at: pt(11)); m.b.sync(at: pt(12)); m.b.sync(at: pt(12.5)); m.a.sync(at: pt(13))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(list.contains("Asked after on"), "\(mac): Remember on again, the question asked after is missing: \(list)")
            #expect(!list.contains(Self.lastAsked) && !list.contains(Self.secret), "\(mac): a question from before the switch-off is back: \(list)")
        }
    }

    // MARK: (b) Off, then on again: the next run syncs, with no new question (finding 2)

    /// How Remember is turned off and on again on A before any run.
    enum Toggle: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Off as the shell does it (forgotten, its clear queued, saved off), the queue done; then saved on.
        case settled
        /// The queue busy all along (as behind a commit holding the questions' lock): saved off and on before the mark
        /// and the clear run; then they run.
        case queueBusy
        var testDescription: String { rawValue }
    }

    /// Remember turned off on `mac` at `minute` and on again just after, no question asked: once this returns, the
    /// switch-off's clear and both saves are done.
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

    /// The review's case: A turned Remember off and on again before any run saw it off, and asked nothing since. A's
    /// next run brings iCloud's questions back into A's file (A's own, never in iCloud, stays gone).
    @Test(arguments: Toggle.allCases)
    func rememberOffThenOnAgainSyncsAtTheNextRunWithNoQuestionAsked(_ toggle: Toggle) throws {
        // Fails today: the switch-off's own clear left it `.cleared`; only a question written into the file, or a look
        // under the questions' lock at no question AND Remember off, ends it (`switchOffHolds`,
        // ICloudSyncEngine+Questions.swift:181). Remember is on again before any run saw it off, so every commit is
        // refused as "Remember off" (the review: until a question is asked or the input method restarts): A's file stays
        // empty.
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

    /// The upload: A cleared its questions ("Clear" in Settings, before any run since), B asked one after that Clear, then
    /// A turned Remember off and on again, asking nothing. A's next run writes B's new question into A's file and puts the
    /// Clear up; B, at its next run, keeps only the question asked after the Clear.
    @Test func aClearMadeBeforeRememberWentOffAndOnAgainGoesUpAtTheNextRun() throws {
        // Fails today, as above: A's run refuses its `.local` commit (the switch-off never ends with Remember on again)
        // and waits: nothing goes up, and the Clear stays in A's record only.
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

    // MARK: (c) A run with nothing to commit makes no Clear of the switch-off

    /// What follows the switch-off's clear on A.
    enum Then: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Saved off, then on again with no run between; nothing asked.
        case onAgain
        /// Saved off, then on again with no run between; a question asked on A after the switch-on.
        case onAgainAndAsked
        /// Saved off, a run with Remember off, then on again (the control).
        case runOffThenOn
        var testDescription: String { rawValue }
    }

    /// A and B in step (all three questions on both and in iCloud, A's record has seen them). Remember is turned off on
    /// A; a run comes after the mark is written and before the clear runs (held on the queue): it reads A's file, still
    /// as iCloud's, and has nothing to commit. Then the clear, the save, and `then`; A's run, B's, A's, B's. Turning
    /// Remember off is no Clear: B keeps all three, iCloud and A's record hold no Clear; A gets them back once on again.
    @Test(arguments: Then.allCases)
    func aRunWithNothingToCommitBeforeTheSwitchOffsClearMakesNoSharedClear(_ then: Then) throws {
        // Fails today for `onAgainAndAsked`: the run with nothing to commit read A's file before the clear and the mark
        // after it (and deleted it), then recorded those questions as seen (`commitMerge`, ICloudSyncEngine+Questions.swift
        // :127, which doesn't look at `before.marked`). The question asked after the switch-on ends the switch-off
        // (`QuestionsSwitchOff.written`), so A's next run, with no mark and no switch-off, finds them gone and takes that
        // for a Clear dated by the newest of them: it goes up and B drops all three. `onAgain` passes today only because
        // the switch-off never ends there (finding 2): a fix of finding 2 must keep it passing. `runOffThenOn` passes
        // (a run with Remember off forgets what was seen).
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
        if then != .onAgain {  // `onAgain`: finding 2's case (above)
            #expect(all.isSubset(of: Set(m.a.questions)), "Remember on again, iCloud's questions didn't come back to A: \(m.a.questions)")
        }
        if then == .onAgainAndAsked {
            #expect(m.b.questions.contains("Asked after on"), "B didn't get the question asked after the switch-on: \(m.b.questions)")
        }
    }
}
