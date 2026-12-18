import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9, round 4 (the independent review of pull request #16 at ac06d88: "an older clear can
/// release the guard before the switch-off's own clear", privacy). "Remember recent questions" turned off on A while a
/// Clear and then a question's save, both queued before, are still waiting on the questions' file queue; the switch is
/// saved off at once, before either runs:
///
/// - Between the older Clear and the older question's save, A's file holds no question and the config says Remember off.
///   That is not the switch-off's own clear: whatever looks then (a run that doesn't sync the questions, a commit of a
///   run going on), the switch-off still holds afterwards.
/// - Remember turned on again, a run that comes after the older question is written and before the switch-off's own
///   clear writes nothing into A's file and puts nothing up: that question, asked before Remember went off, never reaches
///   iCloud or B, and never comes back to A.
/// - The switch-off's own clear done (the switch was saved off before it), the switch-off is over: with Remember on, a
///   question asked syncs.
///
/// Gated as round 3 (`Quality079QuestionsForgetRound3AcceptanceTests.QueueGate`): the order is the test's, no timing;
/// every wait is for its event, bounded only so that a broken run fails instead of hanging; every gate is opened on the
/// way out. Through the sync review's rig (`ProbeWorld`, `ProbeMac`) and round 1's Macs.
@Suite(.serialized)
struct Quality079QuestionsForgetRound4AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R3 = Quality079QuestionsForgetRound3AcceptanceTests
    static let secret = R1.secret
    /// Asked on A just before Remember was turned off: its save is still queued, behind the older Clear.
    static let lastAsked = R3.lastAsked

    /// What looks at A's file with no question and Remember saved off, after the older Clear and before the older
    /// question's save.
    enum Between: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// A run of A's with Remember off (it doesn't sync the questions): the review's case.
        case runWithRememberOff
        /// The first commit of a run of A's that started before, Remember still on and the file still as it was: the
        /// switch is saved off and the older Clear done just before that commit's checks.
        case commitOfARunGoingOn
        /// Nothing: the control (no completion is seen before the older question is written).
        case nothing
        var testDescription: String { rawValue }
    }

    /// Where A's run with Remember on again comes: the older question written, the switch-off's own clear not yet.
    enum Window: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The switch-off's mark not written yet.
        case afterQuestion
        /// Its mark written (the run reads it and deletes it).
        case afterMark
        var testDescription: String { rawValue }
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let between: Between
        let window: Window
        var testDescription: String { "\(between), run at \(window)" }
        static let all = Between.allCases.flatMap { between in Window.allCases.map { Case(between: between, window: $0) } }
    }

    /// On a busy questions' file queue (as while a commit holds the questions' lock), in this order: the older Clear
    /// (`older`), the save of `lastAsked`, then `forgetQuestionsSeen()` returns (its mark queued) and the switch-off's own
    /// clear is queued, as the shell queues it; the switch is saved off. The queue goes on to just after the older Clear,
    /// where `between` looks; Remember is saved on again; the queue goes on to `window`, where A's run comes. That run
    /// writes nothing into A's file and puts nothing up; once the queue is done, no run brings `lastAsked` (nor the
    /// secret, never in iCloud) to iCloud, B or back to A, and a question asked with Remember on syncs.
    @Test(arguments: R3.Older.allCases, Case.all)
    func anOlderClearDoesNotEndTheSwitchOffBeforeItsOwnClear(_ older: R3.Older, _ c: Case) throws {
        // Fails today for `runWithRememberOff` and `commitOfARunGoingOn`, in both windows, after both older Clears: the
        // look at "complete" (`ICloudSyncEngine.switchOffHolds`, ICloudSyncEngine+Questions.swift:183, from
        // `questionsNotSynced` :194 and from `commitQuestions` :158) sees no question in A's file, left by the older
        // Clear, and Remember saved off, and ends the switch-off (`QuestionsSwitchOff.holds`, QuestionsSwitchOff.swift:98),
        // though its own clear (`cleared`) never came. The older question's save then puts `lastAsked` back into the file,
        // no switch-off going on; Remember on again, A's run finds the file as it read it and Remember on, and puts
        // `lastAsked` up (`earlierSwitchOff`: and writes iCloud's questions into A's file); B gets it, and it comes back
        // to A after the switch-off's clear. `nothing` passes today: with no look in between, the switch-off holds until
        // its own clear (round 3's fix).
        let m = R1.macs("r4-\(older)-\(c.between)-\(c.window)")
        let url = m.a.engine.questionsURL
        let busy = R3.QueueGate()
        var gates = [busy]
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
        let afterOlderClear = R3.QueueGate()
        let asked = QuestionHistory.Entry(question: Self.lastAsked, answer: "an answer", date: pt(6.3))
        QuestionHistory.updateLater(at: url) { $0.record(asked) }
        let afterQuestion = R3.QueueGate()
        m.a.engine.forgetQuestionsSeen()  // Remember turned off: from here on no run writes or uploads
        let afterMark = R3.QueueGate()
        QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }  // its own clear
        gates += [afterOlderClear, afterQuestion, afterMark]
        let icloudBefore = R1.icloudData(m.drive)

        // The switch saved off with both older writes still queued; the queue goes on to just after the older Clear.
        var first = "no look between"
        switch c.between {
        case .runWithRememberOff, .nothing:
            R1.save(m.a, false, at: pt(6.9))
            busy.open()
            try #require(afterOlderClear.waitReached(), "setup: the questions' file queue never came to the older Clear's end")
            try #require(R3.questions(R3.data(url)).isEmpty, "setup: A's file after the older Clear: \(R3.questions(R3.data(url)))")
            if c.between == .runWithRememberOff {
                let (report, commits) = R3.run(m.a, at: pt(7))
                first = "a run with Remember off (commits tried: \(commits), \(report.outcome))"
            }
        case .commitOfARunGoingOn:
            var engine = m.a.engine
            engine.now = { pt(7) }
            var reached: Bool?
            var commits: [ICloudSyncEngine.QuestionsCommit] = []
            engine.beforeQuestionsCommit = { commit in
                commits.append(commit)
                guard reached == nil else { return }
                R1.save(m.a, false, at: pt(6.9))
                busy.open()
                reached = afterOlderClear.waitReached() && R3.questions(R3.data(url)).isEmpty
            }
            let report = engine.run()
            try #require(reached == true,
                         "setup: A's run came to no commit, or the older Clear didn't leave A's file without a question (commits tried: \(commits), \(report.outcome))")
            first = "a run going on, its first commit after the older Clear (commits tried: \(commits), \(report.outcome))"
        }
        try #require(!m.a.config.rememberQuestions, "setup: Remember isn't saved off")

        // Remember on again; the queue goes on to `window`: the older question written, the own clear not yet.
        R1.save(m.a, true, at: pt(7.2))
        afterOlderClear.open()
        try #require(afterQuestion.waitReached(), "setup: the questions' file queue never came to the older question's end")
        if c.window == .afterMark {
            afterQuestion.open()
            try #require(afterMark.waitReached(), "setup: the questions' file queue never came to the switch-off's mark")
        }
        let fileBefore = R3.data(url)
        try #require(R3.questions(fileBefore) == [Self.lastAsked], "setup: A's file at \(c.window): \(R3.questions(fileBefore))")
        let (report, commits) = R3.run(m.a, at: pt(7.5))
        let fileAfter = R3.data(url), icloudAfter = R1.icloudData(m.drive)
        for gate in gates { gate.open() }
        QuestionHistory.fileQueue.sync {}
        let what = "\(c.window), after \(first)"
        #expect(fileAfter == fileBefore,
                "\(what): A's run wrote A's questions file before the switch-off's own clear: \(R3.questions(fileAfter)) (commits tried: \(commits), \(report.outcome))")
        #expect(icloudAfter == icloudBefore,
                "\(what): iCloud's questions changed before the switch-off's own clear: \(R3.questions(icloudAfter)) (commits tried: \(commits), \(report.outcome))")
        #expect(!R3.questions(icloudAfter).contains(Self.lastAsked),
                "\(what): a question asked before Remember went off went up before the switch-off's own clear")

        // The own clear done, the switch saved off before it: over. Remember is on: the next runs sync.
        #expect(!m.a.questions.contains(Self.lastAsked), "A's file after the switch-off's clear: \(m.a.questions)")
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(!list.contains(Self.lastAsked) && !list.contains(Self.secret),
                    "\(what): \(mac) has a question A had before Remember went off: \(list)")
        }
        m.a.ask("Asked after on", at: pt(10))
        m.a.sync(at: pt(11)); m.b.sync(at: pt(12)); m.b.sync(at: pt(12.5)); m.a.sync(at: pt(13))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(list.contains("Asked after on"), "\(what): \(mac): Remember on, the question asked is missing: \(list)")
            #expect(!list.contains(Self.lastAsked) && !list.contains(Self.secret),
                    "\(what): \(mac): a question from before Remember went off is back: \(list)")
        }
    }
}
