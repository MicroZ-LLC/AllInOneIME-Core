import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ICloudSyncQuestionsCommitTests {
    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)

    static func uploaded(_ mac: ProbeMac) -> [String] {
        let url = mac.engine.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        return (try? Data(contentsOf: url)).flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    static func macWithAnUploadPending(in world: ProbeWorld) -> ProbeMac {
        let a = ProbeMac("commit-A", in: world, drive: world.drive("commit")) { $0.iCloudSync = Self.on }
        a.ask("First", at: pt(1))
        a.sync(at: pt(2))
        a.ask("Private second", at: pt(3))
        return a
    }

    @Test func theSeamIsCalledBeforeTheUploadAndTheUploadIsMade() {
        let world = ProbeWorld()
        let a = Self.macWithAnUploadPending(in: world)
        var engine = a.engine
        engine.now = { pt(4) }
        let seen = ICloudSyncQuestionsRaceTests.Box<[ICloudSyncEngine.QuestionsCommit]>([])
        engine.beforeQuestionsCommit = { seen.value.append($0) }
        let report = engine.run()
        #expect(seen.value == [.upload], "an upload alone: \(seen.value)")
        #expect(report.outcome == .synced)
        #expect(Self.uploaded(a).contains("Private second"))
        withExtendedLifetime(world) {}
    }

    @Test func questionsClearedJustBeforeTheUploadAreNotPutUp() {
        let world = ProbeWorld()
        let a = Self.macWithAnUploadPending(in: world)
        var engine = a.engine
        engine.now = { pt(4) }
        let url = a.engine.questionsURL
        engine.beforeQuestionsCommit = { commit in
            guard commit == .upload else { return }
            _ = try? QuestionHistory.update(at: url) { $0 = QuestionHistory() }
        }
        let report = engine.run()
        #expect(!Self.uploaded(a).contains("Private second"), "cleared, but put up: \(Self.uploaded(a))")
        #expect(a.questions.isEmpty)
        #expect(report.outcome == .waiting && report.waitingFor.contains(.recentQuestions), "\(report.outcome)")
        a.sync(at: pt(5))
        #expect(Self.uploaded(a).isEmpty && a.questions.isEmpty, "after the next run: iCloud \(Self.uploaded(a)), A \(a.questions)")
        withExtendedLifetime(world) {}
    }

    @Test func questionsClearedJustBeforeTheLocalWriteAreNotWrittenBack() {
        let world = ProbeWorld()
        let drive = world.drive("commit-local")
        let a = ProbeMac("commit-A", in: world, drive: drive) { $0.iCloudSync = Self.on }
        let b = ProbeMac("commit-B", in: world, drive: drive) { $0.iCloudSync = Self.on }
        a.ask("Mine", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("From B", at: pt(4))
        b.sync(at: pt(5))
        var engine = a.engine
        engine.now = { pt(6) }
        let url = a.engine.questionsURL
        let seen = ICloudSyncQuestionsRaceTests.Box<[ICloudSyncEngine.QuestionsCommit]>([])
        engine.beforeQuestionsCommit = { commit in
            seen.value.append(commit)
            _ = try? QuestionHistory.update(at: url) { $0 = QuestionHistory() }
        }
        let report = engine.run()
        #expect(seen.value == [.local], "stopped at the first commit: \(seen.value)")
        #expect(a.questions.isEmpty, "cleared, but written back: \(a.questions)")
        #expect(report.outcome == .waiting)
        withExtendedLifetime(world) {}
    }

    static func macsWithAMergePending(_ world: ProbeWorld, _ name: String) -> (a: ProbeMac, b: ProbeMac) {
        let drive = world.drive(name)
        let a = ProbeMac("commit-A", in: world, drive: drive) { $0.iCloudSync = Self.on }
        let b = ProbeMac("commit-B", in: world, drive: drive) { $0.iCloudSync = Self.on }
        a.ask("Mine", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("From B", at: pt(4))
        b.sync(at: pt(5))
        a.ask("Mine, not up yet", at: pt(5.5))
        return (a, b)
    }

    static func run(_ mac: ProbeMac, at date: Date, before kind: ICloudSyncEngine.QuestionsCommit,
                    _ act: @escaping () -> Void) -> (report: ICloudSyncEngine.Report, commits: [ICloudSyncEngine.QuestionsCommit]) {
        var engine = mac.engine
        engine.now = { date }
        let commits = ICloudSyncQuestionsRaceTests.Box<[ICloudSyncEngine.QuestionsCommit]>([])
        engine.beforeQuestionsCommit = { commit in
            commits.value.append(commit)
            if commit == kind { act() }
        }
        return (engine.run(), commits.value)
    }

    @Test func aQuestionAskedBeforeTheLocalWriteMakesTheRunWaitAndTheNextRunSyncsIt() {
        let world = ProbeWorld()
        let (a, b) = Self.macsWithAMergePending(world, "commit-ask-local")
        let url = a.engine.questionsURL
        let (report, commits) = Self.run(a, at: pt(6), before: .local) {
            _ = try? QuestionHistory.update(at: url) { $0.record(.init(question: "Asked meanwhile", answer: "an answer", date: pt(6.1))) }
        }
        #expect(commits == [.local], "no commit after the refused one: \(commits)")
        #expect(report.outcome == .waiting && report.waitingFor == [.recentQuestions], "\(report.outcome) \(report.waitingFor)")
        #expect(a.questions == ["Asked meanwhile", "Mine, not up yet", "Mine"], "the file as the user left it: \(a.questions)")
        #expect(a.state.questionsCleared == nil, "a question asked is no Clear")
        #expect(!Self.uploaded(a).contains("Mine, not up yet"))
        a.sync(at: pt(7)); b.sync(at: pt(8))
        #expect(a.questions == ["Asked meanwhile", "Mine, not up yet", "From B", "Mine"], "A: \(a.questions)")
        #expect(b.questions == a.questions, "B: \(b.questions)")
        withExtendedLifetime(world) {}
    }

    @Test func aQuestionAskedBetweenTheLocalWriteAndTheUploadMakesTheRunWaitAndTheNextRunSyncsIt() {
        let world = ProbeWorld()
        let (a, b) = Self.macsWithAMergePending(world, "commit-ask-upload")
        let url = a.engine.questionsURL
        let (report, commits) = Self.run(a, at: pt(6), before: .upload) {
            _ = try? QuestionHistory.update(at: url) { $0.record(.init(question: "Asked meanwhile", answer: "an answer", date: pt(6.1))) }
        }
        #expect(commits == [.local, .upload], "\(commits)")
        #expect(report.outcome == .waiting && report.waitingFor == [.recentQuestions], "\(report.outcome)")
        #expect(a.questions == ["Asked meanwhile", "Mine, not up yet", "From B", "Mine"], "the merge and the question: \(a.questions)")
        #expect(!Self.uploaded(a).contains("Mine, not up yet"), "put up after the file changed: \(Self.uploaded(a))")
        #expect(a.state.questionsCleared == nil, "a question asked is no Clear")
        a.sync(at: pt(7)); b.sync(at: pt(8))
        #expect(b.questions == a.questions, "B: \(b.questions), A: \(a.questions)")
        withExtendedLifetime(world) {}
    }

    @Test func rememberTurnedOffInTheConfigFileStopsTheCommitWithTheFileUnchanged() {
        let world = ProbeWorld()
        let (a, _) = Self.macsWithAMergePending(world, "commit-switch")
        let (report, commits) = Self.run(a, at: pt(6), before: .local) {
            a.edit(at: pt(6)) { $0.rememberQuestions = false }
        }
        #expect(commits == [.local])
        #expect(report.outcome == .waiting, "\(report.outcome)")
        #expect(a.questions == ["Mine, not up yet", "Mine"], "nothing merged into the file: \(a.questions)")
        #expect(!Self.uploaded(a).contains("Mine, not up yet"))
        #expect(a.state.questionsSeen.isEmpty && a.state.questionsCleared == nil, "Remember off is no Clear")
        withExtendedLifetime(world) {}
    }

    @Test func theUploadIsCheckedAgainstWhatTheRunWroteItself() {
        let world = ProbeWorld()
        let (a, b) = Self.macsWithAMergePending(world, "commit-own-write")
        let (report, commits) = Self.run(a, at: pt(6), before: .upload) {}
        #expect(commits == [.local, .upload])
        #expect(report.outcome == .synced, "\(report.outcome)")
        #expect(Self.uploaded(a) == ["Mine, not up yet", "From B", "Mine"], "\(Self.uploaded(a))")
        #expect(Set(a.state.questionsSeen.keys) == Set(a.questions.map(ICloudSyncEngine.questionHash)))
        b.sync(at: pt(7))
        #expect(b.questions == a.questions)
        withExtendedLifetime(world) {}
    }

    @Test func aRunWithNothingToCommitCommitsNothingAndRecordsWhatItSaw() throws {
        let world = ProbeWorld()
        let (a, _) = Self.macsWithAMergePending(world, "commit-nothing")
        a.sync(at: pt(6))
        var state = a.state
        state.questionsSeen = [:]
        try state.write(to: a.engine.stateURL)
        let (report, commits) = Self.run(a, at: pt(7), before: .local) {}
        #expect(commits.isEmpty, "\(commits)")
        #expect(report.outcome == .synced, "\(report.outcome)")
        #expect(!a.questions.isEmpty && Set(a.state.questionsSeen.keys) == Set(a.questions.map(ICloudSyncEngine.questionHash)))
        withExtendedLifetime(world) {}
    }

    @Test func aRunThatReadAMarkLeavesNothingSeenWhenItsUploadIsRefused() throws {
        let world = ProbeWorld()
        let (a, b) = Self.macsWithAMergePending(world, "commit-mark")
        let url = a.engine.questionsURL
        try Data(ICloudSync.dateText(pt(5.8)).utf8).write(to: a.engine.forgottenURL)
        let (report, commits) = Self.run(a, at: pt(6), before: .upload) {
            _ = try? QuestionHistory.update(at: url) { $0 = QuestionHistory() }
        }
        #expect(commits == [.local, .upload] && report.outcome == .waiting, "\(commits) \(report.outcome)")
        #expect(a.state.questionsSeen.isEmpty && a.state.questionsCleared == nil, "a mark read: nothing seen, no Clear")
        a.sync(at: pt(7)); b.sync(at: pt(8))
        #expect(b.questions.contains("From B") && b.questions.contains("Mine"), "B: \(b.questions)")
        withExtendedLifetime(world) {}
    }

    @Test func forgettingBeforeTheFirstRecordLeavesTheMark() {
        let world = ProbeWorld()
        let a = ProbeMac("commit-first", in: world, drive: world.drive("commit-first")) { $0.iCloudSync = Self.on }
        #expect(!FileManager.default.fileExists(atPath: a.engine.stateURL.path), "setup: no record yet")
        let marked = DispatchSemaphore(value: 0)
        a.engine.forgetQuestionsSeen { _ in marked.signal() }
        #expect(marked.wait(timeout: .now() + 5) == .success, "no report")
        #expect(FileManager.default.fileExists(atPath: a.engine.forgottenURL.path))
        withExtendedLifetime(world) {}
    }
}
