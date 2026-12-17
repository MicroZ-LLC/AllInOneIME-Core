import Foundation
import Testing
@testable import AllInOneIMECore

/// The engine's seam before each commit of the recent questions (`ICloudSyncEngine.beforeQuestionsCommit`), and what
/// it guards: questions deleted here after the run began (Clear, "Remember recent questions" off) are neither written
/// back nor put up in iCloud, also when the run had nothing to write here (an upload alone).
@Suite(.serialized)
struct ICloudSyncQuestionsCommitTests {
    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)

    /// iCloud's questions.json, as its questions.
    static func uploaded(_ mac: ProbeMac) -> [String] {
        let url = mac.engine.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        return (try? Data(contentsOf: url)).flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    /// A Mac with a question iCloud doesn't have yet: its next run only uploads (its own list is the merge).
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
            _ = try? QuestionHistory.update(at: url) { $0 = QuestionHistory() }  // Clear, as the shell's store does it
        }
        let report = engine.run()
        #expect(!Self.uploaded(a).contains("Private second"), "cleared, but put up: \(Self.uploaded(a))")
        #expect(a.questions.isEmpty)
        #expect(report.outcome == .waiting && report.waitingFor.contains(.recentQuestions), "\(report.outcome)")
        #expect(a.state.questionsSeen.isEmpty, "the questions cleared are not recorded as seen")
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
}
