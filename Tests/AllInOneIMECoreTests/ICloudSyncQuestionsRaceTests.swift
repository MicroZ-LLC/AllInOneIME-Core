import Foundation
import Testing
@testable import AllInOneIMECore

/// The iCloud sync's merge of the recent questions (`ICloudSyncEngine.syncQuestions`, on its own queue) and `@question`
/// recording one (`QuestionHistoryStore.record`, on the main thread) both rewrite the same file: neither may write over
/// what the other wrote, so a question asked while the sync merges is never lost.
@Suite(.serialized)
struct ICloudSyncQuestionsRaceTests {
    final class Box<T>: @unchecked Sendable {  // handed between threads only across a semaphore (happens-before)
        var value: T
        init(_ value: T) { self.value = value }
    }

    /// A question recorded as `@question` records it (the shell's `QuestionHistoryStore.record`): handed to the file's
    /// queue, not waited for. `done` gets the outcome, on that queue.
    static func record(_ entry: QuestionHistory.Entry, at url: URL,
                       done: @escaping @Sendable (Result<(history: QuestionHistory, setAside: String?), Error>) -> Void = { _ in }) {
        QuestionHistory.updateLater(at: url, { $0.record(entry) }, done: done)
    }

    /// `record`, waited for (its `done`) at most `deadline`, on the test's thread: nil once the question is in the file,
    /// else what went wrong. Something holding the file's lock all that time (a merge stuck in its commit) fails the
    /// round here instead of hanging it; the write, still queued, is handed back in `pending`, to be waited for.
    static func written(_ entry: QuestionHistory.Entry, at url: URL, within deadline: TimeInterval,
                        pending: inout [Pending]) -> String? {
        let finished = DispatchSemaphore(value: 0)
        let failure = Box<Error?>(nil)  // set before `finished` is signalled, read after it
        record(entry, at: url) { result in
            if case let .failure(error) = result { failure.value = error }
            finished.signal()
        }
        guard finished.wait(timeout: .now() + deadline) == .success else {
            pending.append(("the write of \"\(entry.question)\"", finished))  // still queued: handed back
            return "the question was not written within \(deadline) s: the file's lock (or its queue) was held all that time"
        }
        return failure.value.map { "the question was not written: \($0)" }
    }

    /// What a round saw: the merges a question was recorded in the middle of (after the merge read this Mac's file,
    /// before it committed), the merges that completed (`.done`), and what went wrong, in words. `abandoned`: the
    /// merges it stopped waiting for (not finished within the deadline), still running on their own thread; `unwritten`:
    /// the questions' writes it stopped waiting for (`written`), still queued: whoever let them go waits for them
    /// (`ended`) before the test's folder goes, or they read and write it as it is removed (a write makes it again).
    struct Round {
        var overlapped = 0
        var done = 0
        var problems: [String] = []
        var abandoned: [Merge] = []
        var unwritten: [Pending] = []
    }

    /// Something a round let go still running: its name, and what it signals once it ends.
    typealias Pending = (name: String, finished: DispatchSemaphore)

    /// The merges and the questions' writes a round abandoned, waited for at most `deadline` each (after whatever held
    /// them was let go): the names of those still running then.
    static func ended(_ outcome: Round, within deadline: TimeInterval = 10) -> [String] {
        let pending: [Pending] = outcome.abandoned.map { ($0.name, $0.finished) } + outcome.unwritten
        return pending.filter { $0.finished.wait(timeout: .now() + deadline) != .success }.map { $0.name }
    }

    /// The race made real, round after round. Each question is recorded on the file's queue while a merge on another
    /// thread is held between its read of this Mac's file and one of its commits (`beforeQuestionsCommit`, the engine's
    /// seam): every one of them overlaps a merge, on any machine, fast or slow. The window alternates between the local
    /// write (`.local`) and the upload (`.upload`, after the merge was written here). After each overlapped merge, one
    /// more runs with nothing in its way. At the end of the round this Mac's file and iCloud's both hold the four
    /// questions and iCloud's newest one: the merges really merged, both ways, and lost nothing. An overlap is counted
    /// only when the merge was let go by the question written: a merge whose wait timed out, or a question not written
    /// in time, fails the round, saying so.
    @Test func aQuestionAskedWhileTheSyncMergesIsKept() throws {
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        for round in 0..<20 {
            let outcome = Self.round(round, engine: mac.engine, cloud: cloud)
            #expect(outcome.problems.isEmpty, "round \(round): \(outcome.problems.joined(separator: "; "))")
            #expect(outcome.overlapped == 4, "round \(round): \(outcome.overlapped) of 4 questions recorded inside a merge")
            #expect(outcome.done >= 1, "round \(round): no merge completed (.done): nothing was merged")
            let running = Self.ended(outcome)  // before the next round, or the rig's folder, goes
            #expect(running.isEmpty, "round \(round): still running after 10 s: \(running)")
            if !outcome.problems.isEmpty { return }  // one round's story is enough
        }
    }

    /// A merge that never ends fails the round within the deadline, saying so: the test neither hangs nor passes. The
    /// round hands the merge back; let go, it still waits out its barrier and commits into the rig's folder, so it is
    /// waited for before the folder goes.
    @Test func aMergeThatNeverEndsFailsTheRoundClearly() throws {
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        let release = DispatchSemaphore(value: 0)
        var stuck = mac.engine
        stuck.beforeQuestionsCommit = { _ in
            // swiftlint:disable:next blocking_call
            _ = release.wait(timeout: .now() + 10)  // a merge stuck (until the test lets it go)
        }
        let start = Date()
        let outcome = Self.round(0, engine: stuck, cloud: cloud, deadline: 0.3)
        let took = Date().timeIntervalSince(start)
        release.signal(); release.signal()  // both of its commits let go
        #expect(outcome.abandoned.count == 1, "the merge the round gave up on, handed back: \(outcome.abandoned.map(\.name))")
        let running = Self.ended(outcome)
        #expect(running.isEmpty, "the merge let go still running after 10 s: \(running)")
        #expect(outcome.problems.contains { $0.contains("did not finish within 0.3 s") }, "\(outcome.problems)")
        #expect(outcome.done == 0)
        #expect(took < 2, "the round gave up after \(took) s")
    }

    /// A question whose write never comes, the file's lock held all along by a merge stuck in its commit, fails the round
    /// within the deadline, saying so: the test neither hangs nor passes. The merge held at its commit, never let go by
    /// the question, times out there, and that is said too: it counts as no overlap. Once the lock is let go, the merge
    /// the round gave up on (blocked on that lock, beside the question's write) and the write are both waited for before
    /// the rig's folder goes: whichever takes the lock first, the merge reads and may write that folder.
    @Test func aQuestionStuckBehindTheFileLockFailsTheRoundClearly() throws {
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        let locked = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0), unlocked = DispatchSemaphore(value: 0)
        let taken = Box(false)  // only the first merge's thread touches it
        var stuck = mac.engine
        stuck.beforeQuestionsCommit = { commit in
            // At the first question's commit (`.local`), before the merge is held there, a merge stuck in its commit
            // takes the file's lock and keeps it (on a thread of its own, until the test lets it go).
            guard commit == .local, !taken.value else { return }
            taken.value = true
            DispatchQueue.global().async {
                QuestionHistory.fileLock.lock()
                locked.signal()
                _ = release.wait(timeout: .now() + 10)
                QuestionHistory.fileLock.unlock()
                unlocked.signal()
            }
            _ = locked.wait(timeout: .now() + 10)
        }
        let start = Date()
        let outcome = Self.round(0, engine: stuck, cloud: cloud, deadline: 0.3)
        let took = Date().timeIntervalSince(start)
        release.signal()
        let drained = DispatchSemaphore(value: 0)
        QuestionHistory.fileQueue.async { drained.signal() }  // the question's write, once the lock is let go
        #expect(unlocked.wait(timeout: .now() + 10) == .success, "the stuck merge never let the file's lock go")
        #expect(drained.wait(timeout: .now() + 10) == .success, "the question's write never ended")
        #expect(outcome.abandoned.count == 1, "the merge the round gave up on, handed back: \(outcome.abandoned.map(\.name))")
        let running = Self.ended(outcome)
        #expect(running.isEmpty, "the merge let go still running after 10 s: \(running)")
        #expect(outcome.problems.contains { $0.contains("the question was not written within 0.3 s") }, "\(outcome.problems)")
        #expect(outcome.problems.contains { $0.contains("its wait there timed out after 0.3 s") }, "\(outcome.problems)")
        #expect(outcome.overlapped == 0)
        #expect(took < 2, "the round gave up after \(took) s")
    }

    /// A merge started on another thread: its result once `finished` is signalled.
    struct Merge {
        let name: String
        let result = Box<ICloudSyncEngine.QuestionsResult?>(nil)
        let finished = DispatchSemaphore(value: 0)
    }

    /// One round on a fresh questions file: four questions, each recorded inside a merge, each followed by a merge with
    /// nothing in its way. `deadline`: how long any one wait may take before the round gives up, saying what it waited for.
    /// Every wait is for its event (a merge at its commit or ended, the question recorded, a merge finished), so the
    /// deadline only tells a hang from a machine under load (other suites' raced runs on the same questions lock and
    /// queue, in one parallel run): generous. Only the test's thread touches the round's state; a merge's thread only its
    /// own `Merge`, how its wait at the barrier ended and the engine's record.
    static func round(_ round: Int, engine base: ICloudSyncEngine, cloud: URL, deadline: TimeInterval = 60) -> Round {
        let url = base.questionsURL
        try? FileManager.default.removeItem(at: url)
        let t0 = SyncRig.t0
        var outcome = Round()
        let state = Box(ICloudSync.State())  // the engine's record, used by one merge at a time
        var turn = 0
        var newest = ""
        // A merge started on its own thread, `hook` before each commit (after the engine's own seam, if it has one);
        // `ended` signalled once it finished.
        func start(_ name: String, ended: DispatchSemaphore? = nil,
                   hook: @escaping @Sendable (ICloudSyncEngine.QuestionsCommit) -> Void) -> Merge? {
            // Another Mac's question in iCloud, older than any asked here: the merge has something to write here.
            turn += 1
            newest = "theirs \(round) \(turn)"
            let theirs = QuestionHistory(entries: [.init(question: newest, answer: "a", date: t0.addingTimeInterval(Double(turn)))])
            do {
                try ICloudSyncEngine.encodedQuestions(theirs, cleared: nil).write(to: cloud, options: .atomic)
            } catch {
                outcome.problems.append("\(name): iCloud's file not written: \(error)")
                return nil
            }
            var engine = base
            let seam = base.beforeQuestionsCommit
            engine.beforeQuestionsCommit = { seam($0); hook($0) }
            let merge = Merge(name: name)
            DispatchQueue.global().async { [engine] in
                var report = ICloudSyncEngine.Report(outcome: .synced)
                merge.result.value = engine.syncQuestions(remote: true, entry: nil, state: &state.value,
                                                          now: t0.addingTimeInterval(86_400), report: &report)
                merge.finished.signal()
                ended?.signal()
            }
            return merge
        }
        // Its result, or nil (and the problem said) if it didn't finish within the deadline.
        func finish(_ merge: Merge) -> ICloudSyncEngine.QuestionsResult? {
            guard merge.finished.wait(timeout: .now() + deadline) == .success else {
                outcome.problems.append("\(merge.name) did not finish within \(deadline) s")
                outcome.abandoned.append(merge)  // still running: handed back, to be waited for
                return nil
            }
            guard let result = merge.result.value else {  // set before `finished` is signalled
                outcome.problems.append("\(merge.name) finished without a result")
                return nil
            }
            if case .failed = result { outcome.problems.append("\(merge.name): \(result)") }
            if case .skipped = result { outcome.problems.append("\(merge.name): \(result)") }
            if case .done = result { outcome.done += 1 }
            return result
        }
        let asked = (0..<4).map { "asked \(round) \($0)" }
        for (index, question) in asked.enumerated() {
            let window: ICloudSyncEngine.QuestionsCommit = index.isMultiple(of: 2) ? .local : .upload
            // The barrier: the merge waits at that commit until the question is in the file; the test records it only
            // once the merge is there (it has read this Mac's file, and not committed yet), and lets it go once the
            // question is written. The test waits for the merge there, or ended without coming there (then at once, not
            // at the deadline). How the merge's wait ended (`barrier`, set on its thread) is read once it says it went
            // on (`left`): a wait that timed out let it commit before the question was written, which is no overlap.
            let inWindow = DispatchSemaphore(value: 0), recorded = DispatchSemaphore(value: 0), left = DispatchSemaphore(value: 0)
            let held = Box(false)
            let barrier = Box<DispatchTimeoutResult?>(nil)
            let name = "round \(round), question \(index): the merge held at its \(window) commit"
            guard let merge = start(name, ended: inWindow, hook: { commit in
                guard commit == window, !held.value else { return }
                held.value = true
                inWindow.signal()
                barrier.value = recorded.wait(timeout: .now() + deadline)
                left.signal()
            }) else { return outcome }
            let came = inWindow.wait(timeout: .now() + deadline) == .success
            if came, !held.value {
                let result = merge.result.value.map { "\($0)" } ?? "no result"
                outcome.problems.append("\(merge.name): ended (\(result)) before that commit, so nothing overlapped it")
            } else if !came {
                outcome.problems.append("\(merge.name): never reached that commit within \(deadline) s, so nothing overlapped it")
            } else {
                let entry = QuestionHistory.Entry(question: question, answer: "an answer", date: t0.addingTimeInterval(3_600 + Double(index)))
                if let problem = Self.written(entry, at: url, within: deadline, pending: &outcome.unwritten) {
                    outcome.problems.append("\(merge.name): \(problem)")
                } else {
                    recorded.signal()
                }
                if left.wait(timeout: .now() + deadline) != .success {
                    outcome.problems.append("\(merge.name): still held there after another \(deadline) s")
                } else if barrier.value != .success {
                    outcome.problems.append("\(merge.name): its wait there timed out after \(deadline) s, so it went on to commit "
                                            + "before the question was written: nothing overlapped it")
                } else {
                    outcome.overlapped += 1
                }
            }
            // Overlapped, it may complete or wait (a commit refused: the question came in during the run).
            guard finish(merge) != nil, outcome.problems.isEmpty else { return outcome }
            // The next merge, nothing in its way: it completes.
            guard let next = start("round \(round), question \(index): the merge after it", hook: { _ in }),
                  let result = finish(next) else { return outcome }
            if case .done = result {} else { outcome.problems.append("\(next.name): \(result), expected .done") }
        }
        // This Mac's file and iCloud's: the four questions asked (the newest) and iCloud's newest question, nothing lost.
        let expected = Set(asked + [newest])
        let here = Set(QuestionHistory.load(from: url).entries.map(\.question))
        if here != expected { outcome.problems.append("this Mac's file: \(here.sorted()), expected \(expected.sorted())") }
        let there = (try? Data(contentsOf: cloud)).flatMap(ICloudSyncEngine.decodedQuestions).map { Set($0.history.entries.map(\.question)) }
        if there != expected { outcome.problems.append("iCloud's file: \(there.map { $0.sorted() } ?? []), expected \(expected.sorted())") }
        return outcome
    }

    /// Recording a question never waits for a merge going on (it holds the file's lock): it returns at once, and the
    /// question is written once the merge is done. The main thread, where `@question` records it, never waits.
    @Test func recordingDoesNotWaitForAMergeInProgress() throws {
        let rig = try SyncRig()
        let url = rig.root.appendingPathComponent("questions.json")
        QuestionHistory.fileLock.lock()  // a merge in progress
        let start = Date()
        Self.record(.init(question: "asked during a merge", answer: "an answer", date: SyncRig.t0), at: url)
        let took = Date().timeIntervalSince(start)
        usleep(200_000)
        #expect(!FileManager.default.fileExists(atPath: url.path), "not written while the merge holds the file")
        QuestionHistory.fileLock.unlock()
        QuestionHistory.fileQueue.sync {}
        #expect(took < 0.05, "returned after \(took) s")
        #expect(QuestionHistory.load(from: url).entries.map(\.question) == ["asked during a merge"])
    }
}
