import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsForgetAcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let secret = "Secret on A"

    enum Step: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case markOnly
        case markAndClear
        case shellOrder
        case saveFirst
        var testDescription: String { rawValue }
    }

    enum Commit: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case local, upload
        var kind: ICloudSyncEngine.QuestionsCommit { self == .local ? .local : .upload }
        var testDescription: String { rawValue }
    }

    struct Macs {
        let world: ProbeWorld
        let drive: URL
        let a: ProbeMac
        let b: ProbeMac
    }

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

    struct Outcome {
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

    @Test(arguments: Step.allCases, Commit.allCases)
    func rememberTurnedOffDuringARunLeavesNoQuestionInTheFileAndUploadsNothing(_ step: Step, _ commit: Commit) throws {
        let o = try Self.race(step, at: commit, name: "1-\(step)-\(commit)")
        try #require(o.called, "setup: the run made no \(commit) commit (\(o.outcome))")
        if step == .markOnly, commit == .local {
            #expect(o.fileAfterRun == o.fileBefore, "only the mark there, but the run wrote this Mac's file (\(o.outcome))")
        }
        #expect(o.file.isEmpty, "Remember off, but this Mac's file has \(o.file) (\(o.outcome))")
        #expect(!o.uploadChanged, "Remember off during the run, but the run changed iCloud's questions: \(o.icloud) (\(o.outcome))")
        #expect(!o.icloud.contains(Self.secret), "a question of this Mac went up after Remember was turned off: \(o.icloud)")
        #expect(!o.onB.contains(Self.secret), "B got a question this Mac's user had turned off: \(o.onB)")
        #expect(o.fileLater.isEmpty, "this Mac's next run (Remember off) wrote questions back: \(o.fileLater)")
    }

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

    @Test(arguments: Commit.allCases)
    func aQuestionDeletedDuringARunDoesNotComeBackAndTheAddedOnesStay(_ commit: Commit) throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-forget-4-\(commit)")
        let a = ProbeMac("q079-fA", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-fB", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("Deleted one", at: pt(1))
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

    @Test(arguments: [Step.markOnly, .shellOrder], Commit.allCases)
    func rememberOffThenOnKeepsOnlyTheQuestionsAskedAfter(_ step: Step, _ commit: Commit) throws {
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

    @Test func aHundredRacedRunsLeaveNoQuestionAnywhere() throws {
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
        a.ask("A four", at: pt(12))
        a.sync(at: pt(13)); b.sync(at: pt(14))
        #expect(b.questions == ["A four"] + expected.prefix(4), "B after one more: \(b.questions)")
    }
}
