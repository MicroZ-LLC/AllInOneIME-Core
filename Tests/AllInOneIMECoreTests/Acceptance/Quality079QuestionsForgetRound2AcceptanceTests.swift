import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9, round 2 (review of pull request #16, findings 1 and 2; the shell review's finding 1).
/// "Remember recent questions" turned off holds until the switch-off is complete, whatever a sync run does with the
/// forgotten mark meanwhile.
///
/// Turning Remember off, as the Mac's shell does it (round 1, `Quality079QuestionsForgetAcceptanceTests`): (1)
/// `forgetQuestionsSeen()`, on the main thread; (2) the file's clear, queued on the questions' file queue (it waits while a
/// commit holds `QuestionHistory.fileLock`); (3) the switch saved in the config file. The switch-off is COMPLETE when this
/// Mac's questions file has no question (empty or missing) AND the config file says Remember off. Until then no run writes
/// or uploads a question this Mac had before `forgetQuestionsSeen()` returned, and no run merges iCloud's questions into
/// this Mac's file, even a run that reads and deletes the mark itself (today a run deletes every mark it reads, so the
/// switch-off is undone for every commit after that read: the review's finding 1).
///
/// The points reached here through public entry points, with no new seam: the mark there before the run starts (the run
/// reads the questions, then the mark, and deletes it), the mark at the run's `.local` or `.upload` commit
/// (`beforeQuestionsCommit`, round 1's seam), and a second run that starts before the clear and the save (the first run
/// saw the mark at its commit and left it). The steps not done at that point (the clear, the save) are done once the runs
/// end: in the app the clear waits for the run's lock and the save follows. Deterministic: no thread, no timing, except
/// `forgetQuestionsSeen` called while the test holds the questions' lock (it must not wait for it).
///
/// The points that need a new seam (after the run read the questions and before it reads the marks; between a commit's
/// checks and its write) and the failure report are in `Quality079QuestionsForgetHooksAcceptanceTests`.
@Suite(.serialized)
struct Quality079QuestionsForgetRound2AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    static let secret = R1.secret

    /// Where the switch-off comes in A's run.
    enum Point: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Before the run starts: it reads the questions (the secret still there), then the mark.
        case beforeRun
        /// Just before the run's first commit of that kind (round 1's points, kept here for the later-run checks).
        case local, upload
        /// At the first run's `.local` commit (it refuses, the mark is left); a second run starts before the clear and the
        /// save: two runs back to back.
        case secondRun
        var testDescription: String { rawValue }
    }

    /// The steps done at the point: the mark only (the shell's order: the clear queued, the save not yet), or the mark and
    /// the clear (the save not yet).
    static let steps: [R1.Step] = [.markOnly, .markAndClear]

    /// What a raced switch-off left.
    struct Outcome {
        /// A's file before the run, and as the runs left it, before the steps not done yet (the clear, the save).
        var fileBefore: Data?
        var fileAfterRuns: Data?
        /// iCloud's `questions.json` changed by A's runs (before the steps left are done).
        var uploadedInRuns: Bool
        /// A's questions once the switch-off is complete.
        var fileDone: [String]
        /// After A's next runs and B's (Remember off on A): A's file, whether iCloud's file changed at all since before the
        /// raced run, iCloud's questions, B's.
        var fileLater: [String]
        var uploadedEver: Bool
        var icloud: [String]
        var onB: [String]
        /// Remember on again on A (the switch syncs: B, which took the off, needs a run to take the on before its questions
        /// sync), and the runs after: A's, B's, iCloud's questions.
        var onAgain: [(String, [String])]
        var called: Bool
        var outcome: String
    }

    static func data(_ url: URL) -> Data? { try? Data(contentsOf: url) }

    /// A's run raced with the switch-off at `point`, up to `step`; the rest done once the runs end; then the runs after,
    /// then Remember on again.
    static func race(_ point: Point, _ step: R1.Step, name: String, onAgain: Bool = true) throws -> Outcome {
        let m = R1.macs(name)
        let url = m.a.engine.questionsURL
        let icloudBefore = R1.icloudData(m.drive), fileBefore = data(url)
        var rest: () throws -> Void = {}
        var called = true
        var report: ICloudSyncEngine.Report
        switch point {
        case .beforeRun:
            rest = try R1.turnOff(m.a, step, at: pt(6.9))
            report = m.a.sync(at: pt(7))
        case .local, .upload:
            (report, called) = try R1.run(m.a, at: pt(7), before: point == .local ? .local : .upload) {
                rest = try R1.turnOff(m.a, step, at: pt(7))
            }
        case .secondRun:
            (report, called) = try R1.run(m.a, at: pt(7), before: .local) { rest = try R1.turnOff(m.a, step, at: pt(7)) }
            report = m.a.sync(at: pt(7.2))
        }
        let fileAfterRuns = data(url)
        let uploadedInRuns = R1.icloudData(m.drive) != icloudBefore
        try rest()
        let fileDone = m.a.questions
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        var o = Outcome(fileBefore: fileBefore, fileAfterRuns: fileAfterRuns, uploadedInRuns: uploadedInRuns, fileDone: fileDone,
                        fileLater: m.a.questions, uploadedEver: R1.icloudData(m.drive) != icloudBefore,
                        icloud: R1.icloudQuestions(m.drive), onB: m.b.questions, onAgain: [], called: called,
                        outcome: "\(report.outcome)")
        guard onAgain else { return o }
        R1.save(m.a, true, at: pt(10))
        m.a.ask("Asked after on", at: pt(10.5))
        m.a.sync(at: pt(11)); m.b.sync(at: pt(12)); m.b.sync(at: pt(12.5)); m.a.sync(at: pt(13))
        o.onAgain = [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))]
        return o
    }

    /// The checks every raced switch-off must pass: the problems found. `localWritten`: the run's `.local` commit was made
    /// before the switch-off (it is at the `.upload` commit), so A's file holds its merge until the clear runs.
    static func problems(_ o: Outcome, _ step: R1.Step, localWritten: Bool = false) -> [String] {
        var out: [String] = []
        if !o.called { out.append("setup: the run made no commit to race (\(o.outcome))") }
        // Nothing written into A's file by the runs: as before them (mark only), or as the clear left it (no question).
        let afterRuns = o.fileAfterRuns.flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
        if step == .markOnly, !localWritten, o.fileAfterRuns != o.fileBefore {
            out.append("the runs wrote A's file before the clear ran: \(afterRuns)")
        }
        if step == .markAndClear, !afterRuns.isEmpty { out.append("the runs wrote questions into A's cleared file: \(afterRuns)") }
        if o.uploadedInRuns { out.append("the runs changed iCloud's questions after the switch-off: \(o.icloud)") }
        if !o.fileDone.isEmpty { out.append("switch-off complete, A's file has \(o.fileDone)") }
        if !o.fileLater.isEmpty { out.append("A's later runs (Remember off) wrote questions back: \(o.fileLater)") }
        if o.uploadedEver { out.append("a run changed iCloud's questions after the switch-off: \(o.icloud)") }
        if o.icloud.contains(secret) { out.append("A's question went up after the switch-off: \(o.icloud)") }
        if o.onB.contains(secret) { out.append("B got A's question asked before the switch-off: \(o.onB)") }
        for (mac, list) in o.onAgain {
            if list.contains(secret) { out.append("\(mac): Remember on again, a question from before the switch-off is back: \(list)") }
            if !list.contains("Asked after on") { out.append("\(mac): Remember on again, the question asked after is missing: \(list)") }
        }
        return out
    }

    // MARK: (a, d) The switch-off arriving at a point of the run, the clear and the save after it

    @Test(arguments: Point.allCases, steps)
    func aSwitchOffHoldsUntilTheClearAndTheSaveAreDone(_ point: Point, _ step: R1.Step) throws {
        // Fails today for `beforeRun` and `secondRun` (both steps): the run reads the questions, then the mark, and deletes
        // it (`syncQuestions`, ICloudSyncEngine+Questions.swift, the `for mark in marks` loop). Its commits then find no
        // mark, the file as the run read it and the config still on (the save not done): `.markOnly` writes the merge
        // (B's questions and the secret) into A's file and uploads the secret; `.markAndClear` merges B's questions into
        // A's cleared file (the run read it empty). `local`/`upload` (round 1's points) pass.
        let o = try Self.race(point, step, name: "r2-\(point)-\(step)")
        let found = Self.problems(o, step, localWritten: point == .upload)
        #expect(found.isEmpty, "\(found.joined(separator: "; ")) (\(o.outcome))")
    }

    // MARK: (f) 200 raced runs

    /// Every point and step above, in a fixed order, 25 times each, each a fresh pair of Macs: 0 runs that leave a question
    /// in A's file, upload one or bring one to B after the switch-off (Remember on again: the test above).
    @Test func twoHundredRacedRunsUploadAndWriteNothingAfterTheSwitchOff() throws {
        // Fails today: the `beforeRun` and `secondRun` runs (100 of 200).
        var failed = 0
        var first: [String] = []
        for i in 0..<200 {
            let point = Point.allCases[i % Point.allCases.count]
            let step = Self.steps[(i / Point.allCases.count) % Self.steps.count]
            let found = Self.problems(try Self.race(point, step, name: "r2-f-\(i)", onAgain: false), step, localWritten: point == .upload)
            if !found.isEmpty {
                failed += 1
                if first.count < 4 { first.append("\(i) \(point)/\(step): \(found[0])") }
            }
        }
        #expect(failed == 0, "\(failed) of 200 raced runs wrote or uploaded a question after the switch-off (first: \(first))")
    }

    // MARK: (b) Control: the upload done before the switch-off

    /// A's run puts the secret up and ends; then Remember is turned off (all three steps). That upload stays (turning
    /// Remember off is no Clear: `ICloudSyncReviewTests.s7RememberOffOn`); A's file is empty and no later run changes
    /// iCloud's questions. Passes today: the "off after the run" control.
    @Test func anUploadDoneBeforeTheSwitchOffIsTheOffAfterTheRunControl() throws {
        let m = R1.macs("r2-b-control")
        m.a.sync(at: pt(7))
        try #require(R1.icloudQuestions(m.drive).contains(Self.secret), "setup: the run put A's question up")
        let uploaded = R1.icloudData(m.drive)
        _ = try R1.turnOff(m.a, .shellOrder, at: pt(7.5))
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        #expect(m.a.questions.isEmpty, "Remember off; A's file has \(m.a.questions)")
        #expect(R1.icloudData(m.drive) == uploaded, "a run after the switch-off changed iCloud's questions: \(R1.icloudQuestions(m.drive))")
    }

    // MARK: (c) The caller does not wait for a commit

    /// `forgetQuestionsSeen()` is called on the main thread: it returns while a commit holds `QuestionHistory.fileLock`
    /// (here the test holds it, as a commit writing a slow file would). The bound (5 s) is generous: it returns at once or
    /// never. Passes today (it takes no lock); a fix that waits for the lock in it fails.
    @Test func forgetQuestionsSeenReturnsWhileACommitHoldsTheQuestionsLock() throws {
        let m = R1.macs("r2-c")
        let engine = m.a.engine
        let done = DispatchSemaphore(value: 0)
        QuestionHistory.fileLock.lock()
        DispatchQueue.global().async {
            engine.forgetQuestionsSeen()
            done.signal()
        }
        let returned = done.wait(timeout: .now() + 5) == .success
        QuestionHistory.fileLock.unlock()
        if !returned { _ = done.wait(timeout: .now() + 30) }
        #expect(returned, "forgetQuestionsSeen() waited for the questions' lock held by a commit (the main thread would hang)")
    }

    // MARK: (e) The mark not written: the switch-off still holds in this process

    /// The mark can't be written (A's folder read-only while `forgetQuestionsSeen()` tries it, at the run's commit); the
    /// clear and the save come after the run. From the switch-off on, the run writes and uploads nothing: A's file stays
    /// as it was at the switch-off. At the `.upload` commit that is the run's `.local` merge, written before the switch-off
    /// (ordered before it, as in `problems(localWritten:)`): it stays until the clear.
    @Test(arguments: R1.Commit.allCases)
    func aSwitchOffWhoseMarkCannotBeWrittenStillHolds(_ commit: R1.Commit) throws {
        // Fails today: `forgetQuestionsSeen` writes the mark with `try?` (ICloudSyncEngine.swift): the failure is silent,
        // and the commits, which only look for the mark's file, write the merge into A's file and upload the secret.
        let m = R1.macs("r2-e-readonly-\(commit)")
        let url = m.a.engine.questionsURL, icloudBefore = R1.icloudData(m.drive)
        let fm = FileManager.default
        var marked = true
        var fileAtSwitchOff: Data?
        let (report, called) = try R1.run(m.a, at: pt(7), before: commit.kind) {
            fileAtSwitchOff = Self.data(url)
            try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: m.a.dir.path)
            defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: m.a.dir.path) }
            m.a.engine.forgetQuestionsSeen()
            QuestionHistory.fileQueue.sync {}  // the mark tried (on that queue) while the folder is still read-only
            marked = fm.fileExists(atPath: m.a.engine.forgottenURL.path)
        }
        try #require(called, "setup: the run made no \(commit) commit (\(report.outcome))")
        try #require(!marked, "setup: the mark was written in a read-only folder (run as root?)")
        if commit == .upload {
            let merged = fileAtSwitchOff.flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
            try #require(merged.contains("Asked on B"), "setup: the run's .local commit didn't write B's question into A's file: \(merged)")
        }
        #expect(Self.data(url) == fileAtSwitchOff,
                "the mark failed; the run wrote A's file after the switch-off: \(m.a.questions) (\(report.outcome))")
        #expect(R1.icloudData(m.drive) == icloudBefore, "the mark failed; the run uploaded: \(R1.icloudQuestions(m.drive))")
        try R1.clear(m.a); R1.save(m.a, false, at: pt(7))
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5))
        #expect(!m.b.questions.contains(Self.secret), "B got A's question asked before the switch-off: \(m.b.questions)")
        #expect(m.a.questions.isEmpty, "A: \(m.a.questions)")
    }

    /// Remember turned off on A while sync is off and A has no sync record yet (`forgetQuestionsSeen` writes no mark then:
    /// nothing syncs); sync is turned on and a run comes before the clear and the save. It uploads nothing.
    @Test func aSwitchOffBeforeSyncIsOnHoldsWhenSyncIsTurnedOnBeforeTheClear() throws {
        // Fails today: `forgetQuestionsSeen` returns early without a mark (no record, sync off in the config); the run
        // then finds no mark, Remember on and the file as it read it, and uploads the secret.
        let world = ProbeWorld()
        let drive = world.drive("r2-e-firstjoin")
        let b = ProbeMac("r2-eB", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        b.ask("Asked on B", at: pt(1)); b.sync(at: pt(2))
        let a = ProbeMac("r2-eA", in: world, drive: drive) { $0.iCloudSync = ICloudSyncSettings(enabled: false, recentQuestions: true) }
        a.ask(Self.secret, at: pt(3))
        a.engine.forgetQuestionsSeen()
        a.edit(at: pt(4)) { $0.iCloudSync.enabled = true }
        let report = a.sync(at: pt(5))
        #expect(!R1.icloudQuestions(drive).contains(Self.secret), "a question went up after the switch-off: \(R1.icloudQuestions(drive)) (\(report.outcome))")
        #expect(a.questions == [Self.secret], "the run merged into A's file before the clear: \(a.questions)")
        try R1.clear(a); R1.save(a, false, at: pt(5.5))
        a.sync(at: pt(6)); b.sync(at: pt(7))
        #expect(!b.questions.contains(Self.secret), "B: \(b.questions)")
        #expect(a.questions.isEmpty, "A: \(a.questions)")
    }

    /// Control (the shell review's finding 1, verified on this code): sync on, A's first run (no record yet) raced at its
    /// commit. `forgetQuestionsSeen` marks while sync is on even with no record; the run uploads nothing. Passes today.
    @Test(arguments: R1.Commit.allCases)
    func aSwitchOffDuringTheFirstJoinHolds(_ commit: R1.Commit) throws {
        let world = ProbeWorld()
        let drive = world.drive("r2-e-join-\(commit)")
        let b = ProbeMac("r2-jB", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        b.ask("Asked on B", at: pt(1)); b.sync(at: pt(2))
        let a = ProbeMac("r2-jA", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        a.ask(Self.secret, at: pt(3))
        try #require(!FileManager.default.fileExists(atPath: a.engine.stateURL.path), "setup: A has a record")
        var rest: () throws -> Void = {}
        let (report, called) = try R1.run(a, at: pt(5), before: commit.kind) { rest = try R1.turnOff(a, .markOnly, at: pt(5)) }
        try #require(called, "setup: A's first run made no \(commit) commit (\(report.outcome))")
        #expect(!R1.icloudQuestions(drive).contains(Self.secret), "A's first run uploaded after the switch-off: \(R1.icloudQuestions(drive))")
        try rest()
        a.sync(at: pt(6)); b.sync(at: pt(7))
        #expect(!b.questions.contains(Self.secret), "B: \(b.questions)")
        #expect(a.questions.isEmpty, "A: \(a.questions)")
    }

    // MARK: (g) Controls: a switch-off ends; Remember on again; a Clear

    /// Turned off at a run's commit, the clear and the save done, then on again AT ONCE (no run between), a new question:
    /// it syncs to B within two runs, and none from before the switch-off comes back. A switch-off state that only a run
    /// seeing Remember off can end would keep refusing here. Passes today.
    @Test func rememberOnAgainWithNoRunBetweenSyncsTheNewQuestions() throws {
        let m = R1.macs("r2-g-onagain")
        var rest: () throws -> Void = {}
        let (report, called) = try R1.run(m.a, at: pt(7), before: .local) { rest = try R1.turnOff(m.a, .markOnly, at: pt(7)) }
        try #require(called, "setup: no commit (\(report.outcome))")
        try rest()
        R1.save(m.a, true, at: pt(7.5))
        m.a.ask("Asked after on", at: pt(7.6))
        m.a.sync(at: pt(8)); m.b.sync(at: pt(9))
        #expect(m.b.questions.contains("Asked after on"), "B: \(m.b.questions)")
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(!list.contains(Self.secret), "\(mac): a question from before the switch-off is back: \(list)")
        }
    }

    /// Remember on, no switch-off: A's and B's questions on both Macs and in iCloud. Passes today.
    @Test func normalSyncWithRememberOnMergesBothMacs() throws {
        let m = R1.macs("r2-g-normal")
        m.a.sync(at: pt(7)); m.b.sync(at: pt(8))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(Set(list) == [Self.secret, "Asked on B", "Shared one"], "\(mac): \(list)")
        }
    }

    /// "Clear" (shared): after a switch-off and on again, a Clear on A still drops on B every question asked before it, and
    /// a question asked after it syncs. Passes today.
    @Test func aClearAfterASwitchOffAndOnStillReachesTheOtherMac() throws {
        let m = R1.macs("r2-g-clear")
        var rest: () throws -> Void = {}
        _ = try R1.run(m.a, at: pt(7), before: .local) { rest = try R1.turnOff(m.a, .markOnly, at: pt(7)) }
        try rest()
        m.a.sync(at: pt(8))
        R1.save(m.a, true, at: pt(9))
        m.a.sync(at: pt(9.5)); m.b.sync(at: pt(9.6))
        try? FileManager.default.removeItem(at: m.a.engine.questionsURL)
        m.a.engine.recordQuestionsClear(at: pt(10))
        m.a.ask("After the Clear", at: pt(11))
        m.a.sync(at: pt(12)); m.b.sync(at: pt(13)); m.a.sync(at: pt(14))
        #expect(m.a.questions == ["After the Clear"], "A: \(m.a.questions)")
        #expect(m.b.questions == ["After the Clear"], "B: \(m.b.questions)")
    }
}
