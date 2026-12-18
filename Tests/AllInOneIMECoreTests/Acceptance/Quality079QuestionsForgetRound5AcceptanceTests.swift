import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9, round 5 (the independent review of pull request #16 at 99d8788, its three findings).
/// "Remember recent questions" turned off on A:
///
/// 1. With A's file already without a question and nothing older queued, the switch-off holds until its own queued clear
///    has run, whatever looks at the file and the config before that (a run with Remember off, a commit of a run going
///    on). Turned on again before that clear, no run restores iCloud's questions into A's file or records them seen, so
///    the clear never becomes a Clear that iCloud and B apply.
/// 2. A switch-off whose save fails (Settings puts Remember back on): once its clear has run, the next run syncs the
///    questions again (iCloud's come back), with no question asked and no relaunch. Before that clear, it still holds.
/// 3. A completed off/on cycle: the run that restores iCloud's questions records them seen, so a deletion of the file
///    before the next run (no Clear recorded: a Clear while the input method wasn't running) is a Clear there, as it is
///    on a Mac that never switched Remember off.
///
/// Gated as rounds 3 and 4 (`Quality079QuestionsForgetRound3AcceptanceTests.QueueGate`): the order is the test's, no
/// timing; every gate is opened on the way out. Through the sync review's rig (`ProbeWorld`, `ProbeMac`) and round 1's
/// Macs.
@Suite(.serialized)
struct Quality079QuestionsForgetRound5AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R3 = Quality079QuestionsForgetRound3AcceptanceTests

    // MARK: 1. An empty file does not end the switch-off before its own clear

    /// What looks at A's file (no question) and the config (Remember off) while the switch-off's own clear is queued.
    enum Look: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// A run of A's with Remember saved off (it doesn't sync the questions): the review's case.
        case runWithRememberOff
        /// The first commit of a run of A's going on, Remember saved off just before that commit's checks.
        case commitOfARunGoingOn
        /// Nothing: the control (passes today).
        case nothing
        var testDescription: String { rawValue }
    }

    /// A joined the sync with no question; B then asked two and put them up. A's file: none. Remember turned off on A as
    /// the shell does it (`forgetQuestionsSeen()`, its own clear queued), nothing older queued; the queue held after the
    /// mark, before the clear. `look` comes; Remember saved on again; two runs of A's; then the clear runs. The runs before
    /// the clear write nothing into A's file and put nothing up; after it, no Clear reaches iCloud or B, and A, Remember
    /// on, gets B's questions back.
    @Test(arguments: Look.allCases)
    func anEmptyFileDoesNotEndTheSwitchOffBeforeItsOwnClear(_ look: Look) throws {
        // Fails today for `runWithRememberOff` and `commitOfARunGoingOn`: the look (`questionsNotSynced` or
        // `commitQuestions`, both through `switchOffHolds`) sees "complete": A's file without a question and Remember off;
        // no write queued before the switch-off is pending, so `QuestionsSwitchOff.holds` (QuestionsSwitchOff.swift:114)
        // ends it while its own clear is still queued. Remember on again, A's runs merge B's questions into A's file and
        // record them seen; the queued clear deletes them, and the next run takes that for a Clear: up to iCloud, B drops
        // them.
        let world = ProbeWorld()
        let drive = world.drive("q079-r5-empty-\(look)")
        let a = ProbeMac("q079-r5A", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        let b = ProbeMac("q079-r5B", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        a.sync(at: pt(1))
        b.ask("Asked on B", at: pt(2)); b.ask("Also on B", at: pt(2.5))
        b.sync(at: pt(3))
        let onB: Set<String> = ["Asked on B", "Also on B"]
        let url = a.engine.questionsURL
        try #require(a.questions.isEmpty && Set(R1.icloudQuestions(drive)) == onB,
                     "setup: A \(a.questions), iCloud \(R1.icloudQuestions(drive))")

        a.engine.forgetQuestionsSeen()  // Remember turned off: its mark queued
        let beforeOwnClear = R3.QueueGate()
        defer {
            beforeOwnClear.open()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(world) {}
        }
        QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }  // its own clear, queued as the shell queues it
        try #require(beforeOwnClear.waitReached(), "setup: the questions' file queue never came to the switch-off's mark")

        var seen = "no look"
        switch look {
        case .runWithRememberOff:
            R1.save(a, false, at: pt(4))
            let (report, commits) = R3.run(a, at: pt(4.5))
            seen = "a run with Remember off (commits tried: \(commits), \(report.outcome))"
        case .commitOfARunGoingOn:
            var engine = a.engine
            engine.now = { pt(4.5) }
            var commits: [ICloudSyncEngine.QuestionsCommit] = []
            engine.beforeQuestionsCommit = { commit in
                if commits.isEmpty { R1.save(a, false, at: pt(4)) }
                commits.append(commit)
            }
            let report = engine.run()
            try #require(!commits.isEmpty, "setup: A's run came to no commit (\(report.outcome))")
            seen = "a run going on, Remember saved off at its first commit (commits tried: \(commits), \(report.outcome))"
        case .nothing:
            R1.save(a, false, at: pt(4))
        }
        try #require(!a.config.rememberQuestions, "setup: Remember isn't saved off")

        // Remember on again before the switch-off's own clear; two runs of A's, the clear still queued.
        R1.save(a, true, at: pt(5))
        let fileBefore = R3.data(url), icloudBefore = R1.icloudData(drive)
        let first = R3.run(a, at: pt(6)), second = R3.run(a, at: pt(7))
        let fileAfter = R3.data(url), icloudAfter = R1.icloudData(drive)
        let runs = "runs: \(first.commits) \(first.report.outcome); \(second.commits) \(second.report.outcome)"
        #expect(fileAfter == fileBefore,
                "after \(seen): A's runs wrote A's questions file before the switch-off's own clear: \(R3.questions(fileAfter)) (\(runs))")
        #expect(icloudAfter == icloudBefore,
                "after \(seen): A's runs changed iCloud's questions before the switch-off's own clear: \(R3.questions(icloudAfter)) (\(runs))")

        // The own clear runs (the switch was saved off before it): over. Remember is on: no Clear, B's questions stay.
        beforeOwnClear.open()
        QuestionHistory.fileQueue.sync {}
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10)); b.sync(at: pt(11))
        let icloud = R1.icloudData(drive).flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(icloud?.cleared == nil,
                "after \(seen): A's switch-off went up as a Clear dated \(String(describing: icloud?.cleared)): iCloud has \(R1.icloudQuestions(drive))")
        #expect(onB.isSubset(of: Set(b.questions)), "after \(seen): B lost its questions to A's switch-off: \(b.questions)")
        #expect(onB.isSubset(of: Set(a.questions)), "after \(seen): Remember on again, B's questions didn't come back to A: \(a.questions)")
        #expect(a.state.questionsCleared == nil,
                "after \(seen): A's record took the switch-off for a Clear: \(String(describing: a.state.questionsCleared))")
    }

    // MARK: 2. A switch-off whose save failed ends once its clear has run

    /// When the save of Remember off fails, as to the switch-off's own clear.
    enum Failed: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The clear (and the mark) already done.
        case afterTheClear
        /// The clear still queued (the queue busy, as behind a commit holding the questions' lock); a run of A's comes
        /// before it.
        case beforeTheClear
        var testDescription: String { rawValue }
    }

    /// Remember switched off in Settings (`SettingsStore.setRememberQuestions(false)`, the shell's hook deleting the
    /// questions as the Mac does: `forgetQuestionsSeen()`, the clear queued), and the save fails: Settings shows Remember on
    /// again (`SettingsStore.save` puts the config back). Before the clear has run, a run writes nothing into A's file and
    /// puts nothing up. After it, A's next run brings iCloud's questions back; no Clear goes up.
    ///
    /// The save fails by A's config file being, for that save only, JSON that isn't an object (`AIConfig.patchingFile`
    /// throws): the same on every platform and as root, where a folder's mode keeps nothing out.
    @Test(arguments: Failed.allCases)
    func aSwitchOffWhoseSaveFailedEndsOnceItsClearHasRun(_ failed: Failed) throws {
        // Fails today, both cases, at the run after the clear: the switch-off's clear is done (`cleared`), but the save
        // never told it Remember off (`QuestionsSwitchOff.configSaved`, QuestionsSwitchOff.swift:88), and Settings put
        // Remember back on, so "complete" (no question and Remember off) never comes either. Every commit is refused as
        // Remember off: A's file stays empty until a question is asked or the input method restarts.
        let m = R1.macs("r5-save-\(failed)")
        let url = m.a.engine.questionsURL, configURL = m.a.engine.configURL
        let store = SettingsStore(configURL: configURL)
        try #require(store.config.rememberQuestions && store.loadError == nil, "setup: A's Settings: \(String(describing: store.loadError))")
        store.questionsForgotten = { [engine = m.a.engine] in
            engine.forgetQuestionsSeen()
            QuestionHistory.updateLater(at: engine.questionsURL) { $0 = QuestionHistory() }
        }
        let busy = failed == .beforeTheClear ? R3.QueueGate() : nil
        defer {
            busy?.open()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(m.world) {}
        }
        store.setRememberQuestions(false)
        if failed == .afterTheClear { QuestionHistory.fileQueue.sync {} }
        let original = try Data(contentsOf: configURL)
        try Data("[]".utf8).write(to: configURL)
        store.save()
        try original.write(to: configURL)
        try #require(store.failedSaves == 1 && store.saveError != nil && store.config.rememberQuestions,
                     "setup: the save didn't fail and go back to Remember on (failed saves: \(store.failedSaves))")
        try #require(m.a.config.rememberQuestions, "setup: A's config file says Remember off")
        let icloud = Set(R1.icloudQuestions(m.drive))
        try #require(icloud == ["Asked on B", "Shared one"], "setup: iCloud: \(icloud)")

        if let busy {
            let fileBefore = R3.data(url), icloudBefore = R1.icloudData(m.drive)
            try #require(R3.questions(fileBefore).contains(R1.secret), "setup: A's file before the clear: \(R3.questions(fileBefore))")
            let (report, commits) = R3.run(m.a, at: pt(7))
            #expect(R3.data(url) == fileBefore,
                    "before the clear: A's run wrote A's questions file: \(R3.questions(R3.data(url))) (commits tried: \(commits), \(report.outcome))")
            #expect(R1.icloudData(m.drive) == icloudBefore,
                    "before the clear: A's run changed iCloud's questions: \(R1.icloudQuestions(m.drive)) (commits tried: \(commits), \(report.outcome))")
            busy.open()
            QuestionHistory.fileQueue.sync {}
        }
        try #require(m.a.questions.isEmpty, "setup: A's file after the clear: \(m.a.questions)")

        let (report, commits) = R3.run(m.a, at: pt(8))
        #expect(Set(m.a.questions) == icloud,
                "the save failed, Remember on: A's run after the clear didn't bring iCloud's questions back: A has \(m.a.questions) (commits tried: \(commits), \(report.outcome))")
        m.a.sync(at: pt(9)); m.b.sync(at: pt(10))
        #expect(Set(m.a.questions) == icloud, "A after a second run: \(m.a.questions)")
        #expect(!m.a.questions.contains(R1.secret) && !R1.icloudQuestions(m.drive).contains(R1.secret) && !m.b.questions.contains(R1.secret),
                "A's question from before the switch-off is back: A \(m.a.questions), iCloud \(R1.icloudQuestions(m.drive)), B \(m.b.questions)")
        #expect(R1.icloudData(m.drive).flatMap(ICloudSyncEngine.decodedQuestions)?.cleared == nil, "a Clear went up")
        #expect(icloud.isSubset(of: Set(m.b.questions)), "B lost questions: \(m.b.questions)")
    }

    // MARK: 3. The run that restores after an off/on cycle records what it restored

    /// What came before A's run that brings iCloud's questions into A's file.
    enum Before: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Remember turned off and on again, the switch-off done (its clear and both saves): the review's case.
        case offAndOnAgain
        /// Nothing (A merely hadn't synced since B asked): the control, the rule for a deletion between two runs.
        case nothing
        var testDescription: String { rawValue }
    }

    /// A's run brings iCloud's questions into A's file. Then the file is deleted with no Clear recorded (a Clear made while
    /// the input method wasn't running, by hand): A's next run takes that for a Clear, as without a switch-off. The
    /// questions it restored don't come back to A, and B drops them.
    @Test(arguments: Before.allCases)
    func aDeletionAfterTheRestoringRunIsAClear(_ before: Before) throws {
        // Fails today for `offAndOnAgain`: the restoring run read the switch-off's mark (`before.marked`), so `commitMerge`
        // (ICloudSyncEngine+Questions.swift:129) records none of the questions it wrote as seen, though its commit was
        // checked against a file after the clear. The next run finds nothing gone from the record and merges iCloud's
        // questions back into A's file: the deletion is lost. `nothing` passes today.
        let m = R1.macs("r5-restore-\(before)")
        let url = m.a.engine.questionsURL
        defer { withExtendedLifetime(m.world) {} }
        if before == .offAndOnAgain {
            R3.offThenOn(m.a, .settled, at: 6.5)
            try #require(m.a.questions.isEmpty && m.a.config.rememberQuestions, "setup: A after off and on: \(m.a.questions)")
        }
        let (report, commits) = R3.run(m.a, at: pt(7))
        let restored = Set(R1.icloudQuestions(m.drive))
        try #require(restored.isSuperset(of: ["Asked on B", "Shared one"]) && Set(m.a.questions) == restored,
                     "setup: A's run didn't bring iCloud's questions into A's file: A \(m.a.questions), iCloud \(restored) (commits tried: \(commits), \(report.outcome))")

        try FileManager.default.removeItem(at: url)  // deleted, no Clear recorded
        let (next, nextCommits) = R3.run(m.a, at: pt(8))
        let back = restored.intersection(m.a.questions)
        #expect(back.isEmpty,
                "\(before): questions deleted after the restoring run came back to A: \(back.sorted()) (commits tried: \(nextCommits), \(next.outcome))")
        let icloud = R1.icloudData(m.drive).flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(icloud?.cleared != nil, "\(before): the deletion didn't go up as a Clear: iCloud has \(R1.icloudQuestions(m.drive))")
        m.b.sync(at: pt(9)); m.a.sync(at: pt(10))
        #expect(restored.intersection(m.b.questions).isEmpty, "\(before): B kept the questions A deleted: \(m.b.questions)")
        #expect(restored.intersection(m.a.questions).isEmpty, "\(before): A got the deleted questions back later: \(m.a.questions)")
    }
}
