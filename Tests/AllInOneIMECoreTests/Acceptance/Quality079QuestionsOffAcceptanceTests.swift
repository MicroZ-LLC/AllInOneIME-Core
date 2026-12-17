import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9 (outside review B5 b): "Remember recent questions" turned off while an iCloud sync
/// run merges the questions. The run reads the questions file, the user turns the switch off (Settings marks the
/// deletion as no Clear, `forgetQuestionsSeen`, then clears the file), and the run then writes the merge it made from
/// what it read. Correct: once the switch is off, no question is in the file, also after the run finishes.
///
/// The order is made by the engine's seam `beforeQuestionsCommit`, called on the run's own thread after the run read the
/// questions and before it commits them (here: before it writes its merge into this Mac's file). The test turns the switch
/// off there, as Settings does. Nothing waits and no lock is held by the test. Through the sync review's rig
/// (`ProbeWorld`, `ProbeMac`).
@Suite(.serialized)
struct Quality079QuestionsOffAcceptanceTests {
    @Test func questionsAreNotWrittenBackAfterRememberIsTurnedOffDuringASync() throws {
        // Failed before the fix: the run read the file and wrote `merged.keeping(now, readAs: history)`; `keeping`
        // (QuestionHistory.swift:158-161) adds what appeared since but never drops what went.
        let world = ProbeWorld()
        let on = ICloudSyncSettings(enabled: true, recentQuestions: true)
        let drive = world.drive("quality079-questions")
        let a = ProbeMac("q079-qA", in: world, drive: drive) { $0.iCloudSync = on }
        let b = ProbeMac("q079-qB", in: world, drive: drive) { $0.iCloudSync = on }
        a.ask("Secret one", at: pt(1))
        a.sync(at: pt(2))
        b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        // A's next run has something to merge (B's question): it writes the file.
        let url = a.engine.questionsURL
        #expect(a.questions == ["Secret one"], "setup")

        var engine = a.engine
        engine.now = { pt(6) }
        let hook = Quality079Round2SyncAcceptanceTests.Hook()
        engine.beforeQuestionsCommit = { commit in
            guard commit == .local, !hook.called else { return }
            hook.called = true
            // "Remember recent questions" turned off now, as Settings does it.
            do { try Quality079Round2SyncAcceptanceTests.turnRememberOff(a, at: pt(6)) } catch { hook.problem = error }
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run made no merge to write (\(report.outcome))")
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        let left = QuestionHistory.load(from: url).entries.map(\.question)
        #expect(left.isEmpty, "turned off, but the run wrote the questions back: \(left) (\(report.outcome))")
    }
}
