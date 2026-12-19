import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Core gaps round (the independent review of pull request #16, its three findings, reproduced on release-0.7.9).
/// "Remember recent questions" turned off on A:
///
/// a. A question whose recording was paused after it took its ticket, before it reached the file queue, is not written
///    after the switch-off's clear (and so never goes up when Remember is on again).
/// b. A sync merge's empty write (a remote Clear applied by a commit past its checks) is not the switch-off's own clear:
///    the switch-off holds until the clear it queued has run.
/// c. Remember off and on again in Settings before the save leaves the questions syncing, as the config says.
///
/// Gated as `Quality079QuestionsForgetRound5AcceptanceTests`: the order is the test's, no timing; every wait is for its
/// event, bounded only so that a broken run fails instead of hanging.
@Suite(.serialized)
struct CoreGapsQuestionsSwitchOffAcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R3 = Quality079QuestionsForgetRound3AcceptanceTests

    /// Blocks the first `updateLater` of `url` between its ticket and its submission until `release()`.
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

    // MARK: a. A recording paused across the switch-off

    @Test func aQuestionPausedBeforeTheSwitchOffIsNotWrittenAfterItsClear() throws {
        // Fails today: `updateLater` took its ticket (older than the switch-off's) and was paused before `fileQueue`; the
        // switch-off began, its clear ran and the switch was saved off; the recording then runs: its ticket is older, so
        // `QuestionsSwitchOff.written` ignores it, and `update` writes the question into the cleared file.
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

        // Remember turned off meanwhile (the shell's order), on another thread: a fix may make it wait for the recording.
        let switchedOff = DispatchSemaphore(value: 0)
        nonisolated(unsafe) let switching = a
        Thread.detachNewThread {
            switching.engine.forgetQuestionsSeen()
            QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }
            QuestionHistory.fileQueue.sync {}
            R1.save(switching, false, at: pt(3))
            switchedOff.signal()
        }
        // Bounded: with a fix that orders them, the switch-off ends only after the release.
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

    // MARK: b. A sync merge's empty write is not the switch-off's clear

    @Test func aMergeThatAppliesARemoteClearDoesNotEndTheSwitchOffBeforeItsOwnClear() throws {
        // Fails today: the merge's empty write (no ticket: made at once) reaches `QuestionsSwitchOff.written` after the
        // switch-off began, so it counts as the switch-off's clear; the save of Remember off then ends the guard while the
        // real clear is still queued. Remember on again, A's run restores B's newer question and records it seen; the
        // queued clear deletes it, and the next run takes that for a Clear: up to iCloud, B drops it.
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
            // The commit is past its checks (it holds the questions' lock): Remember is turned off now.
            a.engine.forgetQuestionsSeen()
            gate = R3.QueueGate()
            QuestionHistory.updateLater(at: url) { $0 = QuestionHistory() }  // its own clear, held behind the gate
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

    // MARK: c. Off and on again before the save

    @Test func rememberTurnedOffAndOnInSettingsBeforeTheSaveLeavesTheQuestionsSyncing() throws {
        // Fails today: `setRememberQuestions(false)` began the switch-off and queued its clear; the switch back on left the
        // config as the file has it, so `save()` writes nothing, no save of Remember off ever tells the switch-off, and
        // every commit is refused as Remember off after the clear: A's file stays empty until a question is asked.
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
