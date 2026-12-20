import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsForgetRound2AcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    static let secret = R1.secret

    enum Point: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case beforeRun
        case local, upload
        case secondRun
        var testDescription: String { rawValue }
    }

    static let steps: [R1.Step] = [.markOnly, .markAndClear]

    struct Outcome {
        var fileBefore: Data?
        var fileAfterRuns: Data?
        var uploadedInRuns: Bool
        var fileDone: [String]
        var fileLater: [String]
        var uploadedEver: Bool
        var icloud: [String]
        var onB: [String]
        var onAgain: [(String, [String])]
        var called: Bool
        var outcome: String
    }

    static func data(_ url: URL) -> Data? { try? Data(contentsOf: url) }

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

    static func problems(_ o: Outcome, _ step: R1.Step, localWritten: Bool = false) -> [String] {
        var out: [String] = []
        if !o.called { out.append("setup: the run made no commit to race (\(o.outcome))") }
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

    @Test(arguments: Point.allCases, steps)
    func aSwitchOffHoldsUntilTheClearAndTheSaveAreDone(_ point: Point, _ step: R1.Step) throws {
        let o = try Self.race(point, step, name: "r2-\(point)-\(step)")
        let found = Self.problems(o, step, localWritten: point == .upload)
        #expect(found.isEmpty, "\(found.joined(separator: "; ")) (\(o.outcome))")
    }

    @Test func twoHundredRacedRunsUploadAndWriteNothingAfterTheSwitchOff() throws {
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

    @Test(arguments: R1.Commit.allCases)
    func aSwitchOffWhoseMarkCannotBeWrittenStillHolds(_ commit: R1.Commit) throws {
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
            QuestionHistory.fileQueue.sync {}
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

    @Test func aSwitchOffBeforeSyncIsOnHoldsWhenSyncIsTurnedOnBeforeTheClear() throws {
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

    @Test func normalSyncWithRememberOnMergesBothMacs() throws {
        let m = R1.macs("r2-g-normal")
        m.a.sync(at: pt(7)); m.b.sync(at: pt(8))
        for (mac, list) in [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))] {
            #expect(Set(list) == [Self.secret, "Asked on B", "Shared one"], "\(mac): \(list)")
        }
    }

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
