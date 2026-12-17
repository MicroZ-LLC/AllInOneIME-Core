import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9 (outside review B5 b): "Remember recent questions" turned off while an iCloud sync
/// run merges the questions. The run reads the questions file, the user turns the switch off (Settings marks the
/// deletion as no Clear, `forgetQuestionsSeen`, then clears the file), and the run then writes the merge it made from
/// what it read. Correct: once the switch is off, no question is in the file, also after the run finishes.
///
/// The order is made by the lock every change to the questions file goes under (`QuestionHistory.fileLock`), not by
/// time: the test holds it before the run starts, so the run's write waits for it. That the run has read the file is seen
/// on disk: a set-aside mark (`QuestionHistory.setAsideMark`) is put next to the file first, and the run deletes it only
/// after it read the file (ICloudSyncEngine.swift:463-467). Then, still holding the lock, the test does what turning the
/// switch off does (the config saved, the mark written, the file cleared as `QuestionHistoryStore.clear` clears it under
/// the lock), and lets the run go on. Through the sync review's rig (`ProbeWorld`, `ProbeMac`).
@Suite(.serialized)
struct Quality079QuestionsOffAcceptanceTests {
    /// What the run returned, from its thread.
    final class Outcome: @unchecked Sendable {
        let finished = DispatchSemaphore(value: 0)
        var report: ICloudSyncEngine.Report?
    }

    @Test func questionsAreNotWrittenBackAfterRememberIsTurnedOffDuringASync() throws {
        // Fails today: the run reads the file at ICloudSyncEngine.swift:451-459 and writes `merged.keeping(now, readAs:
        // history)` at :501; `keeping` (QuestionHistory.swift:158-161) adds what appeared since but never drops what went.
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

        let mark = QuestionHistory.setAsideMark(of: url)
        try Data("2027-01-15T08:00:00Z".utf8).write(to: mark)
        QuestionHistory.fileLock.lock()
        var locked = true
        defer { if locked { QuestionHistory.fileLock.unlock() } }
        var engine = a.engine
        engine.now = { pt(6) }
        let run = engine, outcome = Outcome()
        DispatchQueue.global().async {
            outcome.report = run.run()
            outcome.finished.signal()
        }
        // The run has read the questions file once it took the mark away.
        let deadline = Date().addingTimeInterval(30)
        while FileManager.default.fileExists(atPath: mark.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.002)
        }
        try #require(!FileManager.default.fileExists(atPath: mark.path), "the run never read the questions file")

        // "Remember recent questions" turned off now, as Settings does it.
        a.edit(at: pt(6)) { $0.rememberQuestions = false }
        a.engine.forgetQuestionsSeen()
        _ = try QuestionHistory().write(to: url)  // QuestionHistoryStore.clear, under the lock it takes
        #expect(QuestionHistory.load(from: url).entries.isEmpty, "setup: cleared")
        QuestionHistory.fileLock.unlock()
        locked = false

        try #require(outcome.finished.wait(timeout: .now() + 60) == .success, "the run didn't finish")
        let left = QuestionHistory.load(from: url).entries.map(\.question)
        #expect(left.isEmpty, "turned off, but the run wrote the questions back: \(left) (\(String(describing: outcome.report?.outcome)))")
    }
}
