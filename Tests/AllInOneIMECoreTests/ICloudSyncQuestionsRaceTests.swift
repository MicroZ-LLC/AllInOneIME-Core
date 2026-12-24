import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ICloudSyncQuestionsRaceTests {
    final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ value: T) { self.value = value }
    }

    static func record(_ entry: QuestionHistory.Entry, at url: URL,
                       done: @escaping @Sendable (Result<(history: QuestionHistory, setAside: String?), Error>) -> Void = { _ in }) {
        QuestionHistory.updateLater(at: url, { $0.record(entry) }, done: done)
    }

    static func written(_ entry: QuestionHistory.Entry, at url: URL, within deadline: TimeInterval,
                        pending: inout [Pending]) -> String? {
        let finished = DispatchSemaphore(value: 0)
        let failure = Box<Error?>(nil)
        record(entry, at: url) { result in
            if case let .failure(error) = result { failure.value = error }
            finished.signal()
        }
        guard finished.wait(timeout: .now() + deadline) == .success else {
            pending.append(("the write of \"\(entry.question)\"", finished))
            return "the question was not written within \(deadline) s: the file's lock (or its queue) was held all that time"
        }
        return failure.value.map { "the question was not written: \($0)" }
    }

    struct Round {
        var overlapped = 0
        var done = 0
        var problems: [String] = []
        var abandoned: [Merge] = []
        var unwritten: [Pending] = []
    }

    typealias Pending = (name: String, finished: DispatchSemaphore)

    static func ended(_ outcome: Round, within deadline: TimeInterval = FakeHost.patience) -> [String] {
        let pending: [Pending] = outcome.abandoned.map { ($0.name, $0.finished) } + outcome.unwritten
        return pending.filter { $0.finished.wait(timeout: .now() + deadline) != .success }.map { $0.name }
    }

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
            let running = Self.ended(outcome)
            #expect(running.isEmpty, "round \(round): still running after \(FakeHost.patience) s: \(running)")
            if !outcome.problems.isEmpty { return }
        }
    }

    @Test func aMergeThatNeverEndsFailsTheRoundClearly() throws {
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        let release = DispatchSemaphore(value: 0)
        let waitedOut = Box(false)
        var stuck = mac.engine
        stuck.beforeQuestionsCommit = { _ in
            // swiftlint:disable:next blocking_call
            if release.wait(timeout: .now() + FakeHost.patience) != .success { waitedOut.value = true }
        }
        let outcome = Self.round(0, engine: stuck, cloud: cloud, deadline: 0.3)
        release.signal(); release.signal()
        #expect(outcome.abandoned.count == 1, "the merge the round gave up on, handed back: \(outcome.abandoned.map(\.name))")
        let running = Self.ended(outcome)
        #expect(running.isEmpty, "the merge let go still running after \(FakeHost.patience) s: \(running)")
        #expect(outcome.problems.contains { $0.contains("did not finish within 0.3 s") }, "\(outcome.problems)")
        #expect(outcome.done == 0)
        #expect(!waitedOut.value, "the round waited until the merge was let go instead of giving up")
    }

    @Test func aQuestionStuckBehindTheFileLockFailsTheRoundClearly() throws {
        let rig = try SyncRig()
        let mac = try rig.mac("A") { $0.iCloudSync = ICloudSyncSettings(enabled: true, recentQuestions: true) }
        let cloud = rig.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        try FileManager.default.createDirectory(at: rig.folder.url, withIntermediateDirectories: true)
        let locked = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0), unlocked = DispatchSemaphore(value: 0)
        let taken = Box(false), waitedOut = Box(false)
        var stuck = mac.engine
        stuck.beforeQuestionsCommit = { commit in
            guard commit == .local, !taken.value else { return }
            taken.value = true
            DispatchQueue.global().async {
                QuestionHistory.fileLock.lock()
                locked.signal()
                if release.wait(timeout: .now() + FakeHost.patience) != .success { waitedOut.value = true }
                QuestionHistory.fileLock.unlock()
                unlocked.signal()
            }
            _ = locked.wait(timeout: .now() + FakeHost.patience)
        }
        let outcome = Self.round(0, engine: stuck, cloud: cloud, deadline: 0.3, arriving: FakeHost.patience)
        release.signal()
        let drained = DispatchSemaphore(value: 0)
        QuestionHistory.fileQueue.async { drained.signal() }
        #expect(unlocked.wait(timeout: .now() + FakeHost.patience) == .success, "the stuck merge never let the file's lock go")
        #expect(drained.wait(timeout: .now() + FakeHost.patience) == .success, "the question's write never ended")
        #expect(outcome.abandoned.count == 1, "the merge the round gave up on, handed back: \(outcome.abandoned.map(\.name))")
        let running = Self.ended(outcome)
        #expect(running.isEmpty, "the merge let go still running after \(FakeHost.patience) s: \(running)")
        #expect(outcome.problems.contains { $0.contains("the question was not written within 0.3 s") }, "\(outcome.problems)")
        #expect(outcome.problems.contains { $0.contains("its wait there timed out after 0.3 s") }, "\(outcome.problems)")
        #expect(outcome.overlapped == 0)
        #expect(!waitedOut.value, "the round waited until the merge was let go instead of giving up")
    }

    struct Merge {
        let name: String
        let result = Box<ICloudSyncEngine.QuestionsResult?>(nil)
        let finished = DispatchSemaphore(value: 0)
    }

    static func round(_ round: Int, engine base: ICloudSyncEngine, cloud: URL, deadline: TimeInterval = FakeHost.patience,
                      arriving: TimeInterval? = nil) -> Round {
        let arriving = arriving ?? deadline
        let url = base.questionsURL
        try? FileManager.default.removeItem(at: url)
        let t0 = SyncRig.t0
        var outcome = Round()
        let state = Box(ICloudSync.State())
        var turn = 0
        var newest = ""
        func start(_ name: String, ended: DispatchSemaphore? = nil,
                   hook: @escaping @Sendable (ICloudSyncEngine.QuestionsCommit) -> Void) -> Merge? {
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
        func finish(_ merge: Merge) -> ICloudSyncEngine.QuestionsResult? {
            guard merge.finished.wait(timeout: .now() + deadline) == .success else {
                outcome.problems.append("\(merge.name) did not finish within \(deadline) s")
                outcome.abandoned.append(merge)
                return nil
            }
            guard let result = merge.result.value else {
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
            let came = inWindow.wait(timeout: .now() + arriving) == .success
            if came, !held.value {
                let result = merge.result.value.map { "\($0)" } ?? "no result"
                outcome.problems.append("\(merge.name): ended (\(result)) before that commit, so nothing overlapped it")
            } else if !came {
                outcome.problems.append("\(merge.name): never reached that commit within \(arriving) s, so nothing overlapped it")
            } else {
                let entry = QuestionHistory.Entry(question: question, answer: "an answer", date: t0.addingTimeInterval(3_600 + Double(index)))
                if let problem = Self.written(entry, at: url, within: deadline, pending: &outcome.unwritten) {
                    outcome.problems.append("\(merge.name): \(problem)")
                } else {
                    recorded.signal()
                }
                if left.wait(timeout: .now() + arriving) != .success {
                    outcome.problems.append("\(merge.name): still held there after another \(arriving) s")
                } else if barrier.value != .success {
                    outcome.problems.append("\(merge.name): its wait there timed out after \(deadline) s, so it went on to commit "
                                            + "before the question was written: nothing overlapped it")
                } else {
                    outcome.overlapped += 1
                }
            }
            guard finish(merge) != nil, outcome.problems.isEmpty else { return outcome }
            guard let next = start("round \(round), question \(index): the merge after it", hook: { _ in }),
                  let result = finish(next) else { return outcome }
            if case .done = result {} else { outcome.problems.append("\(next.name): \(result), expected .done") }
        }
        let expected = Set(asked + [newest])
        let here = Set(QuestionHistory.load(from: url).entries.map(\.question))
        if here != expected { outcome.problems.append("this Mac's file: \(here.sorted()), expected \(expected.sorted())") }
        let there = (try? Data(contentsOf: cloud)).flatMap(ICloudSyncEngine.decodedQuestions).map { Set($0.history.entries.map(\.question)) }
        if there != expected { outcome.problems.append("iCloud's file: \(there.map { $0.sorted() } ?? []), expected \(expected.sorted())") }
        return outcome
    }

    @Test func recordingDoesNotWaitForAMergeInProgress() throws {
        let rig = try SyncRig()
        let url = rig.root.appendingPathComponent("questions.json")
        QuestionHistory.fileLock.lock()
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
