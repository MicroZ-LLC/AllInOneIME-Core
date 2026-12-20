import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsOffAcceptanceTests {
    @Test func questionsAreNotWrittenBackAfterRememberIsTurnedOffDuringASync() throws {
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
        let url = a.engine.questionsURL
        #expect(a.questions == ["Secret one"], "setup")

        var engine = a.engine
        engine.now = { pt(6) }
        let hook = Quality079Round2SyncAcceptanceTests.Hook()
        engine.beforeQuestionsCommit = { commit in
            guard commit == .local, !hook.called else { return }
            hook.called = true
            do { try Quality079Round2SyncAcceptanceTests.turnRememberOff(a, at: pt(6)) } catch { hook.problem = error }
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run made no merge to write (\(report.outcome))")
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        let left = QuestionHistory.load(from: url).entries.map(\.question)
        #expect(left.isEmpty, "turned off, but the run wrote the questions back: \(left) (\(report.outcome))")
    }
}
