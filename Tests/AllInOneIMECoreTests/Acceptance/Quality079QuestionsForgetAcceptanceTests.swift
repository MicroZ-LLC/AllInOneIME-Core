import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9 (5-B5 b, 6-B5): "Remember recent questions" turned off while an iCloud sync run merges
/// the questions. Once the user turned it off, no question is in this Mac's questions file, and the run puts none of this
/// Mac's questions up to iCloud: not even one it read before the switch went off.
///
/// What turning it off does, step by step, as the Mac's shell does it today (`SettingsWindow.forgetQuestions`, then the
/// switch's `.onChange` save): (1) the forgotten mark (`ICloudSyncEngine.forgetQuestionsSeen`), at once, on the main
/// thread; (2) the file cleared (`QuestionHistoryStore.clear`), queued on the questions' file queue, so it waits while a
/// commit holds `QuestionHistory.fileLock`; (3) the switch saved in the config file. A run's commit can come between any
/// two of them. The plan's fix: a commit is skipped once the mark is there, and a merge drops what is gone from the file.
///
/// The user acts at the engine's seam `beforeQuestionsCommit`, on the run's own thread, after the run read the questions
/// and before each commit (`.local`: its merge written into this Mac's file; `.upload`: put up to iCloud). Nothing waits,
/// no lock is held by the test, no timing. Through the sync review's rig (`ProbeWorld`, `ProbeMac`).
@Suite(.serialized)
struct Quality079QuestionsForgetAcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let secret = "Secret on A"

    /// How far turning Remember off got when the run's commit comes.
    enum Step: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The mark is there; the file's clear waits for the commit's lock; the switch isn't saved yet.
        case markOnly
        /// Marked and cleared; the switch isn't saved yet.
        case markAndClear
        /// Marked, cleared, saved: the shell's order, done.
        case shellOrder
        /// Saved, marked, cleared: the order the review asks the shell for, done.
        case saveFirst
        var testDescription: String { rawValue }
    }

    enum Commit: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case local, upload
        var kind: ICloudSyncEngine.QuestionsCommit { self == .local ? .local : .upload }
        var testDescription: String { rawValue }
    }

    // MARK: The rig

    struct Macs {
        let world: ProbeWorld
        let drive: URL
        let a: ProbeMac
        let b: ProbeMac
    }

    /// Two synced Macs. A and B share "Shared one"; B asked "Asked on B" since (in iCloud: A's next run writes it into A's
    /// file, its `.local` commit); A asked `secret` since its last run (never in iCloud: A's next run puts it up, its
    /// `.upload` commit).
    static func macs(_ name: String) -> Macs {
        let world = ProbeWorld()
        let drive = world.drive("q079-forget-\(name)")
        let a = ProbeMac("q079-fA", in: world, drive: drive) { $0.iCloudSync = questionsOn }
        let b = ProbeMac("q079-fB", in: world, drive: drive) { $0.iCloudSync = questionsOn }
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        a.ask(secret, at: pt(6))
        return Macs(world: world, drive: drive, a: a, b: b)
    }

    static func icloudData(_ drive: URL) -> Data? {
        try? Data(contentsOf: drive.appendingPathComponent("AllInOneIME").appendingPathComponent(ICloudSync.questionsFile))
    }

    static func icloudQuestions(_ drive: URL) -> [String] {
        icloudData(drive).flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    static func mark(_ mac: ProbeMac) { mac.engine.forgetQuestionsSeen() }
    static func clear(_ mac: ProbeMac) throws { try QuestionHistory.update(at: mac.engine.questionsURL) { $0 = QuestionHistory() } }
    static func save(_ mac: ProbeMac, _ on: Bool, at date: Date) { mac.edit(at: date) { $0.rememberQuestions = on } }

    /// The steps of turning Remember off done at the commit (`step`), and those left, done after the run.
    static func turnOff(_ mac: ProbeMac, _ step: Step, at date: Date) throws -> () throws -> Void {
        switch step {
        case .markOnly:
            mark(mac)
            return { try clear(mac); save(mac, false, at: date) }
        case .markAndClear:
            mark(mac); try clear(mac)
            return { save(mac, false, at: date) }
        case .shellOrder:
            mark(mac); try clear(mac); save(mac, false, at: date)
        case .saveFirst:
            save(mac, false, at: date); mark(mac); try clear(mac)
        }
        return {}
    }

    /// `mac`'s run at `date`, `during` done once just before its first commit of the kind `commit`. Whether it came.
    static func run(_ mac: ProbeMac, at date: Date, before commit: ICloudSyncEngine.QuestionsCommit,
                    during: @escaping () throws -> Void) throws -> (report: ICloudSyncEngine.Report, called: Bool) {
        var engine = mac.engine
        engine.now = { date }
        let hook = Quality079Round2SyncAcceptanceTests.Hook()
        engine.beforeQuestionsCommit = { kind in
            guard kind == commit, !hook.called else { return }
            hook.called = true
            do { try during() } catch { hook.problem = error }
        }
        let report = engine.run()
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        return (report, hook.called)
    }

    /// What one raced run left: this Mac's questions once the switch-off is done, whether iCloud's file changed in the run,
    /// what B has after its next run, and this Mac's after its own next run (Remember off).
    struct Outcome {
        /// This Mac's file before the run, and as the run left it, before the steps left (the queued clear, the save).
        var fileBefore: Data?
        var fileAfterRun: Data?
        var file: [String]
        var uploadChanged: Bool
        var icloud: [String]
        var onB: [String]
        var fileLater: [String]
        var called: Bool
        var outcome: String
    }

    /// Scenario 1: A's run read the questions; Remember is turned off on A up to `step` at the commit `commit`; the rest of
    /// the steps are done once the run ends (in the app the clear waits for the commit's lock; the save follows).
    static func race(_ step: Step, at commit: Commit, name: String) throws -> Outcome {
        let m = macs(name)
        let before = icloudData(m.drive), fileBefore = try? Data(contentsOf: m.a.engine.questionsURL)
        var rest: () throws -> Void = {}
        let (report, called) = try run(m.a, at: pt(7), before: commit.kind) { rest = try turnOff(m.a, step, at: pt(7)) }
        let fileAfterRun = try? Data(contentsOf: m.a.engine.questionsURL)
        try rest()
        let file = m.a.questions
        let uploadChanged = icloudData(m.drive) != before
        let icloud = icloudQuestions(m.drive)
        m.b.sync(at: pt(8))
        m.a.sync(at: pt(9))
        return Outcome(fileBefore: fileBefore, fileAfterRun: fileAfterRun, file: file, uploadChanged: uploadChanged, icloud: icloud,
                       onB: m.b.questions, fileLater: m.a.questions, called: called, outcome: "\(report.outcome)")
    }

    // MARK: (1) Turned off on this Mac during the run

    @Test(arguments: Step.allCases, Commit.allCases)
    func rememberTurnedOffDuringARunLeavesNoQuestionInTheFileAndUploadsNothing(_ step: Step, _ commit: Commit) throws {
        // Fails today for `markOnly` (both commits): `commitQuestions` (ICloudSyncEngine+Questions.swift) checks only that
        // the file is byte for byte what the run read and that the config says Remember on, both still true while only the
        // mark is there; it writes the merge and puts it up, `secret` with it. The clear queued behind it empties the file,
        // but iCloud and B keep `secret`.
        let o = try Self.race(step, at: commit, name: "1-\(step)-\(commit)")
        try #require(o.called, "setup: the run made no \(commit) commit (\(o.outcome))")
        if step == .markOnly, commit == .local {
            // The clear queued behind the commit would hide a merge the run wrongly wrote: the file as the run left it (at
            // the .upload commit the run's .local write, made before the switch-off, is in it).
            #expect(o.fileAfterRun == o.fileBefore, "only the mark there, but the run wrote this Mac's file (\(o.outcome))")
        }
        #expect(o.file.isEmpty, "Remember off, but this Mac's file has \(o.file) (\(o.outcome))")
        #expect(!o.uploadChanged, "Remember off during the run, but the run changed iCloud's questions: \(o.icloud) (\(o.outcome))")
        #expect(!o.icloud.contains(Self.secret), "a question of this Mac went up after Remember was turned off: \(o.icloud)")
        #expect(!o.onB.contains(Self.secret), "B got a question this Mac's user had turned off: \(o.onB)")
        #expect(o.fileLater.isEmpty, "this Mac's next run (Remember off) wrote questions back: \(o.fileLater)")
    }

    // MARK: (2) Turned off on the other Mac, the switch arriving through iCloud during this Mac's run

    /// B turns Remember off and syncs while A's run is between its read of the questions and its commit. B keeps no
    /// question, whatever A's run does, then or in later runs.
    @Test(arguments: Commit.allCases)
    func rememberTurnedOffOnTheOtherMacDuringThisMacsRunLeavesTheOtherMacEmpty(_ commit: Commit) throws {
        let m = Self.macs("2a-\(commit)")
        let (report, called) = try Self.run(m.a, at: pt(7), before: commit.kind) {
            _ = try Self.turnOff(m.b, .shellOrder, at: pt(7))
            m.b.sync(at: pt(7.1))
        }
        try #require(called, "setup: the run made no \(commit) commit (\(report.outcome))")
        #expect(m.b.questions.isEmpty, "B turned Remember off; B's file has \(m.b.questions)")
        m.b.sync(at: pt(8)); m.a.sync(at: pt(9)); m.b.sync(at: pt(10))
        #expect(!m.b.config.rememberQuestions && !m.a.config.rememberQuestions, "setup: the switch reached A")
        #expect(m.b.questions.isEmpty, "B turned Remember off; after A's runs B's file has \(m.b.questions)")
    }

    /// B turned Remember off and synced; A's run takes the switch from iCloud (it writes A's config) after it read A's
    /// config with Remember on. The run then neither writes a merge into A's file nor puts A's questions up. (By design a
    /// switch-off that comes in from another Mac deletes nothing here: `SettingsStore.setRememberQuestions`, "only from
    /// the switch". So A's file keeps what it had, and gets nothing more.)
    @Test func rememberTurnedOffOnTheOtherMacArrivingInThisMacsRunMergesAndUploadsNothing() throws {
        let m = Self.macs("2b")
        _ = try Self.turnOff(m.b, .shellOrder, at: pt(6.5))
        m.b.sync(at: pt(6.6))
        let before = Self.icloudData(m.drive), mine = m.a.questions
        var engine = m.a.engine
        engine.now = { pt(7) }
        var commits: [ICloudSyncEngine.QuestionsCommit] = []
        engine.beforeQuestionsCommit = { commits.append($0) }
        let report = engine.run()
        try #require(!m.a.config.rememberQuestions, "setup: the switch didn't reach A in the run (\(report.outcome))")
        #expect(Self.icloudData(m.drive) == before, "Remember came in off, but the run put questions up: \(Self.icloudQuestions(m.drive))")
        #expect(!Self.icloudQuestions(m.drive).contains(Self.secret), "A's question went up after the switch came in off")
        #expect(m.a.questions == mine, "Remember came in off, but the run merged questions into A's file: \(m.a.questions) (commits tried: \(commits))")
        m.b.sync(at: pt(8))
        #expect(m.b.questions.isEmpty, "B turned Remember off; B's file has \(m.b.questions)")
    }

    // MARK: (3) Controls: turned off before the run's read, and after its write

    @Test func rememberTurnedOffBeforeTheRunLeavesNothingInTheFileAndUploadsNothing() throws {
        let m = Self.macs("3-before")
        _ = try Self.turnOff(m.a, .shellOrder, at: pt(6.5))
        let before = Self.icloudData(m.drive)
        m.a.sync(at: pt(7))
        #expect(m.a.questions.isEmpty, "this Mac's file has \(m.a.questions)")
        #expect(Self.icloudData(m.drive) == before, "the run put questions up: \(Self.icloudQuestions(m.drive))")
        m.b.sync(at: pt(8))
        #expect(!m.b.questions.contains(Self.secret), "B: \(m.b.questions)")
    }

    @Test func rememberTurnedOffAfterTheRunLeavesNothingInTheFile() throws {
        let m = Self.macs("3-after")
        m.a.sync(at: pt(7))
        #expect(Self.icloudQuestions(m.drive).contains(Self.secret), "setup: the run put A's question up before the switch-off")
        _ = try Self.turnOff(m.a, .shellOrder, at: pt(7.5))
        m.a.sync(at: pt(8)); m.b.sync(at: pt(9)); m.a.sync(at: pt(10))
        #expect(m.a.questions.isEmpty, "Remember off; this Mac's file has \(m.a.questions)")
    }

    // MARK: (4) One question deleted, one asked here, during the run; one asked on the other Mac

    /// A's run read its questions; before it commits, one of them is deleted from A's file and A asks a new one. B asked
    /// one before the run. After the runs that follow: the deleted one is nowhere, the new one is on both Macs, and B's
    /// arrived on A.
    @Test(arguments: Commit.allCases)
    func aQuestionDeletedDuringARunDoesNotComeBackAndTheAddedOnesStay(_ commit: Commit) throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-forget-4-\(commit)")
        let a = ProbeMac("q079-fA", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-fB", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("Deleted one", at: pt(1))  // the oldest: its deletion, taken for a Clear at its date, drops no other
        a.ask("Kept one", at: pt(1.5))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4)); b.sync(at: pt(5))
        a.ask("Asked on A", at: pt(6))
        let url = a.engine.questionsURL
        let (report, called) = try Self.run(a, at: pt(7), before: commit.kind) {
            try QuestionHistory.update(at: url) { h in h = QuestionHistory(entries: h.entries.filter { $0.question != "Deleted one" }) }
            try QuestionHistory.update(at: url) { $0.record(.init(question: "Asked on A during the run", answer: "an answer", date: pt(7.2))) }
        }
        try #require(called, "setup: the run made no \(commit) commit (\(report.outcome))")
        #expect(!a.questions.contains("Deleted one"), "deleted during the run, written back by it: \(a.questions) (\(report.outcome))")
        #expect(a.questions.contains("Asked on A during the run"), "asked during the run, lost by it: \(a.questions)")
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10)); b.sync(at: pt(11))
        for (mac, list) in [("A", a.questions), ("B", b.questions), ("iCloud", Self.icloudQuestions(drive))] {
            #expect(!list.contains("Deleted one"), "\(mac): the deleted question came back: \(list)")
            #expect(list.contains("Asked on A during the run") && list.contains("Asked on A") && list.contains("Kept one"),
                    "\(mac): a question of A's is missing: \(list)")
            #expect(list.contains("Asked on B"), "\(mac): B's question is missing: \(list)")
        }
    }

    // MARK: (5) Off during a run, then on again

    /// Remember turned off during A's run (up to `step`), the rest done after, then on again; A asks a new question. The
    /// new one is kept and synced; none of A's own from before the switch-off (never in iCloud) is anywhere. (Questions
    /// iCloud had before it come back: turning Remember off is no Clear, `ICloudSyncReviewTests.s7RememberOffOn`.)
    @Test(arguments: [Step.markOnly, .shellOrder], Commit.allCases)
    func rememberOffThenOnKeepsOnlyTheQuestionsAskedAfter(_ step: Step, _ commit: Commit) throws {
        // Fails today for `markOnly`: the raced run put `secret` up (see scenario 1); turned on again, the next run merges
        // it back from iCloud into A's file.
        let m = Self.macs("5-\(step)-\(commit)")
        var rest: () throws -> Void = {}
        let (report, called) = try Self.run(m.a, at: pt(7), before: commit.kind) { rest = try Self.turnOff(m.a, step, at: pt(7)) }
        try rest()
        try #require(called, "setup: the run made no \(commit) commit (\(report.outcome))")
        try #require(m.a.questions.isEmpty, "setup: switched off, the file has \(m.a.questions)")
        m.a.sync(at: pt(8))
        Self.save(m.a, true, at: pt(9))
        m.a.ask("Asked after on", at: pt(9.5))
        m.a.sync(at: pt(10)); m.b.sync(at: pt(11)); m.a.sync(at: pt(12))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", Self.icloudQuestions(m.drive))] {
            #expect(list.contains("Asked after on"), "\(mac): the question asked after the switch-on is missing: \(list)")
            #expect(!list.contains(Self.secret), "\(mac): a question from before the switch-off is back: \(list)")
        }
    }

    // MARK: (6) The raced run, 100 times

    /// Scenario 1 in 100 runs, each a fresh pair of Macs, cycling through every step and both commits in a fixed order.
    /// The plan's measure: 0 questions in the file after the switch-off in 100 runs; with it, 0 runs that put a question
    /// up and 0 that bring one to B.
    @Test func aHundredRacedRunsLeaveNoQuestionAnywhere() throws {
        // Fails today: every `markOnly` run (25 of 100) puts `secret` up and B gets it; the file count is 0.
        var inFile = 0, uploaded = 0, onB = 0, missed = 0
        var first: [String] = []
        for i in 0..<100 {
            let step = Step.allCases[i % Step.allCases.count]
            let commit = Commit.allCases[(i / Step.allCases.count) % Commit.allCases.count]
            let o = try Self.race(step, at: commit, name: "6-\(i)")
            if !o.called { missed += 1 }
            if !o.file.isEmpty || !o.fileLater.isEmpty || (step == .markOnly && commit == .local && o.fileAfterRun != o.fileBefore) { inFile += 1 }
            if o.uploadChanged || o.icloud.contains(Self.secret) { uploaded += 1 }
            if o.onB.contains(Self.secret) { onB += 1 }
            if (o.uploadChanged || !o.file.isEmpty || o.onB.contains(Self.secret)) && first.count < 4 { first.append("\(i) \(step)/\(commit)") }
        }
        try #require(missed == 0, "setup: \(missed) runs made no commit to race")
        #expect(inFile == 0, "\(inFile) of 100 runs left questions in the file after the switch-off (first: \(first))")
        #expect(uploaded == 0, "\(uploaded) of 100 runs put questions up after the switch-off (first: \(first))")
        #expect(onB == 0, "\(onB) of 100 runs brought this Mac's question to B (first: \(first))")
    }

    // MARK: (7) What must not change: the merge of two Macs' questions

    /// Both Macs' questions, newest first by when they were answered, a question once (its newest wording), at most
    /// `QuestionHistory.limit`; the same on both Macs and in iCloud.
    @Test func twoMacsQuestionsMergeNewestFirstOnceAndUpToTheLimit() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-forget-7")
        let a = ProbeMac("q079-fA", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-fB", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("A one", at: pt(1)); a.ask("same question", at: pt(2)); a.ask("A two", at: pt(3)); a.ask("A three", at: pt(5))
        b.ask("B one", at: pt(2.5)); b.ask("B two", at: pt(4)); b.ask("B three", at: pt(6)); b.ask("Same Question", at: pt(7))
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10)); b.sync(at: pt(11))
        let expected = ["Same Question", "B three", "A three", "B two", "A two"]
        #expect(QuestionHistory.limit == 5, "setup: the limit")
        #expect(a.questions == expected, "A: \(a.questions)")
        #expect(b.questions == expected, "B: \(b.questions)")
        #expect(Self.icloudQuestions(drive) == expected, "iCloud: \(Self.icloudQuestions(drive))")
        // A question asked later on one Mac goes first on both, the oldest goes.
        a.ask("A four", at: pt(12))
        a.sync(at: pt(13)); b.sync(at: pt(14))
        #expect(b.questions == ["A four"] + expected.prefix(4), "B after one more: \(b.questions)")
    }
}
