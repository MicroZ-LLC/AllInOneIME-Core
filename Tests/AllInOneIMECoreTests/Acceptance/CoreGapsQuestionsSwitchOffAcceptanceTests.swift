import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct CoreGapsQuestionsSwitchOffAcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R3 = Quality079QuestionsForgetRound3AcceptanceTests

    final class PausedRecording: @unchecked Sendable {
        private let reached = DispatchSemaphore(value: 0)
        private let go = DispatchSemaphore(value: 0)
        private let first = Locked(initialState: true)

        init(url: URL) {
            let standard = url.standardizedFileURL.path
            QuestionHistory.afterTicket.withLock { hook in
                hook = { [reached, go, first] called in
                    guard called.standardizedFileURL.path == standard, first.withLock({ let was = $0; $0 = false; return was })
                    else { return }
                    reached.signal()
                    _ = go.wait(timeout: .now() + 60)
                }
            }
        }

        func waitReached() -> Bool { reached.wait(timeout: .now() + 30) == .success }
        func release() { go.signal() }
        func uninstall() { QuestionHistory.afterTicket.withLock { $0 = { _ in } } }
    }

    @Test func aQuestionPausedBeforeTheSwitchOffIsNotWrittenAfterItsClear() throws {
        let world = ProbeWorld()
        let drive = world.drive("coregaps-16a")
        let a = ProbeMac("coregaps-16aA", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        let url = a.engine.questionsURL
        a.sync(at: pt(1))
        let paused = PausedRecording(url: url)
        defer {
            paused.release()
            paused.uninstall()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(world) {}
        }
        let asked = "Asked just before the switch-off"
        let recorded = DispatchSemaphore(value: 0)
        let entry = QuestionHistory.Entry(question: asked, answer: "an answer", date: pt(2))
        Thread.detachNewThread {
            QuestionHistory.updateLater(at: url, { $0.record(entry) }, done: { _ in recorded.signal() })
        }
        try #require(paused.waitReached(), "setup: the recording never came to its pause")

        let switchedOff = DispatchSemaphore(value: 0)
        nonisolated(unsafe) let switching = a
        Thread.detachNewThread {
            switching.engine.forgetQuestionsSeen()
            QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
            QuestionHistory.fileQueue.sync {}
            R1.save(switching, false, at: pt(3))
            switchedOff.signal()
        }
        let endedBefore = switchedOff.wait(timeout: .now() + 3) == .success
        paused.release()
        try #require(endedBefore || switchedOff.wait(timeout: .now() + 30) == .success, "setup: the switch-off never finished")
        try #require(recorded.wait(timeout: .now() + 30) == .success, "setup: the recording never ran")
        QuestionHistory.fileQueue.sync {}
        try #require(!a.config.rememberQuestions, "setup: Remember isn't saved off")

        #expect(!a.questions.contains(asked),
                "Remember was turned off, but a question asked just before is in the file again after the clear: \(a.questions)")
        R1.save(a, true, at: pt(4))
        a.sync(at: pt(5))
        #expect(!R1.icloudQuestions(drive).contains(asked),
                "Remember on again, a question the user had forgotten went up to iCloud: \(R1.icloudQuestions(drive))")
    }

    @Test func aMergeThatAppliesARemoteClearDoesNotEndTheSwitchOffBeforeItsOwnClear() throws {
        let world = ProbeWorld()
        let drive = world.drive("coregaps-16b")
        let a = ProbeMac("coregaps-16bA", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        let b = ProbeMac("coregaps-16bB", in: world, drive: drive) { $0.iCloudSync = R1.questionsOn }
        b.ask("Old question", at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        try #require(a.questions == ["Old question"], "setup: A: \(a.questions)")
        b.engine.recordQuestionsClear(at: pt(4))
        try QuestionHistory().write(to: b.engine.questionsURL)
        b.sync(at: pt(5))
        let remote = R1.icloudData(drive).flatMap(ICloudSyncEngine.decodedQuestions)
        try #require(remote?.cleared == pt(4) && remote?.history.entries.isEmpty == true, "setup: iCloud: \(String(describing: remote))")

        let url = a.engine.questionsURL
        var gate: R3.QueueGate?
        var engine = a.engine
        engine.now = { pt(6) }
        let started = Locked(initialState: false)
        engine.questionsCommitChecked = { commit in
            guard commit == .local, !started.withLock({ let was = $0; $0 = true; return was }) else { return }
            a.engine.forgetQuestionsSeen()
            gate = R3.QueueGate()
            QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
        }
        defer {
            gate?.open()
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(world) {}
        }
        let report = engine.run()
        try #require(started.withLock { $0 } && a.questions.isEmpty, "setup: the merge didn't write the Clear into A's file (\(report.outcome)): \(a.questions)")
        try #require(try #require(gate).waitReached(), "setup: the file queue never came to the switch-off's clear")
        R1.save(a, false, at: pt(6.5))
        R1.save(a, true, at: pt(6.6))
        b.ask("Asked on B after the Clear", at: pt(7)); b.sync(at: pt(7.5))
        let icloudBefore = R1.icloudData(drive)
        try #require(R1.icloudQuestions(drive) == ["Asked on B after the Clear"], "setup: iCloud: \(R1.icloudQuestions(drive))")

        let (first, commits) = R3.run(a, at: pt(8))
        #expect(a.questions.isEmpty,
                "before the switch-off's own clear, A's run wrote B's question into A's file: \(a.questions) (commits tried: \(commits), \(first.outcome))")

        gate?.open()
        QuestionHistory.fileQueue.sync {}
        a.sync(at: pt(9)); b.sync(at: pt(10)); a.sync(at: pt(11)); b.sync(at: pt(12))
        let icloud = R1.icloudData(drive).flatMap(ICloudSyncEngine.decodedQuestions)
        #expect(icloud?.cleared == pt(4) && R1.icloudQuestions(drive) == ["Asked on B after the Clear"],
                "A's switch-off went up as a Clear that took B's new question: iCloud cleared \(String(describing: icloud?.cleared)), has \(R1.icloudQuestions(drive)) (was \(R3.questions(icloudBefore)))")
        #expect(b.questions == ["Asked on B after the Clear"], "B lost the question it asked after the Clear: \(b.questions)")
    }

    @Test func rememberTurnedOffAndOnInSettingsBeforeTheSaveLeavesTheQuestionsSyncing() throws {
        let m = R1.macs("coregaps-16c")
        let configURL = m.a.engine.configURL
        let store = SettingsStore(configURL: configURL)
        try #require(store.config.rememberQuestions && store.loadError == nil, "setup: A's Settings: \(String(describing: store.loadError))")
        store.questionsForgotten = { [engine = m.a.engine] in
            engine.forgetQuestionsSeen()
            QuestionHistory.updateLater(at: engine.questionsURL) { $0 = QuestionHistory() }
        }
        defer {
            QuestionHistory.fileQueue.sync {}
            withExtendedLifetime(m.world) {}
        }
        store.setRememberQuestions(false)
        store.setRememberQuestions(true)
        store.save()
        QuestionHistory.fileQueue.sync {}
        try #require(m.a.config.rememberQuestions && m.a.questions.isEmpty, "setup: A: Remember \(m.a.config.rememberQuestions), file \(m.a.questions)")
        let icloud = Set(R1.icloudQuestions(m.drive))
        try #require(icloud == ["Asked on B", "Shared one"], "setup: iCloud: \(icloud)")

        let (report, commits) = R3.run(m.a, at: pt(7))
        #expect(Set(m.a.questions) == icloud,
                "Remember is on, but A's questions don't sync after it was turned off and on in Settings: A has \(m.a.questions) (commits tried: \(commits), \(report.outcome))")
    }
}
