import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 9, round 2: the points of a sync run that no seam reaches today, and the failure report
/// of a switch-off whose mark can't be written. THIS FILE DOES NOT COMPILE until the core has (all three new, nothing
/// else changes for the app):
///
/// - `ICloudSyncEngine.afterQuestionsRead: () -> Void` (default `{}`), called on the run's thread in `syncQuestions`
///   just after it read this Mac's questions file (after `QuestionHistory.fileLock` is released) and before anything
///   else of the questions (today: before the `for mark in marks` loop). The review's finding 1: the switch-off arriving
///   between the run's read of the questions and its read of the marks.
/// - `ICloudSyncEngine.questionsCommitChecked: (_ commit: QuestionsCommit) -> Void` (default `{ _ in }`), called on the
///   run's thread in `commitQuestions` with `QuestionHistory.fileLock` held, after every check passed, just before
///   `write()`. The review's finding 2: the switch-off arriving while a commit is past its checks.
/// - `ICloudSyncEngine.forgetQuestionsSeen(marked: @escaping @Sendable (Error?) -> Void)`, the switch-off with a report:
///   `marked` is called once, on any thread, when the durable mark is written (nil) or couldn't be (the error). The
///   switch-off holds in this process (every commit refuses) from the moment the call returns, whatever `marked` says.
///   `forgetQuestionsSeen()` stays, the same with no report.
///
/// What a commit past its checks does when the switch-off comes (decided here): it completes. It was ordered before the
/// switch-off, like a run that ended just before it (`anUploadDoneBeforeTheSwitchOffIsTheOffAfterTheRunControl`); the
/// only alternative is `forgetQuestionsSeen` waiting for the commit's file I/O on the main thread, which the review rules
/// out. What must hold: every commit that comes to its checks after `forgetQuestionsSeen` returned refuses, until the
/// switch-off is complete (the file without a question, the config off).
@Suite(.serialized)
struct Quality079QuestionsForgetHooksAcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R2 = Quality079QuestionsForgetRound2AcceptanceTests
    static let secret = R1.secret

    /// Where the switch-off comes, with the new seams and the old.
    enum Point: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case beforeRun
        /// After the run read the questions, before it read the marks (`afterQuestionsRead`).
        case afterRead
        case local, upload
        /// While the `.local` commit holds the lock past its checks (`questionsCommitChecked`): its write completes, the
        /// `.upload` commit after it must refuse.
        case localChecked
        case secondRun
        var testDescription: String { rawValue }
    }

    final class Box: @unchecked Sendable {
        var done = false
        var rest: () throws -> Void = {}
        var problem: Error?
        var returnedWhileHeld: Bool?
    }

    /// `forgetQuestionsSeen()` on another thread (as the main thread calls it while the run is on the sync queue): whether
    /// it returned within 5 s. If it didn't, it is left to finish once the caller lets the run go on.
    static func forgetElsewhere(_ engine: ICloudSyncEngine) -> Bool {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            engine.forgetQuestionsSeen()
            done.signal()
        }
        return done.wait(timeout: .now() + 5) == .success
    }

    /// A's run with the switch-off at `point` (up to `step`; at `localChecked` the mark only: the clear can't run while the
    /// commit holds the lock), the rest after the runs; then the runs after and Remember on again (as round 2's `race`).
    static func race(_ point: Point, _ step: R1.Step, name: String, onAgain: Bool = true) throws -> R2.Outcome {
        let m = R1.macs(name)
        let url = m.a.engine.questionsURL
        let icloudBefore = R1.icloudData(m.drive), fileBefore = R2.data(url)
        let box = Box()
        var engine = m.a.engine
        engine.now = { pt(7) }
        func once(_ body: () throws -> Void) {
            guard !box.done else { return }
            box.done = true
            do { try body() } catch { box.problem = error }
        }
        switch point {
        case .beforeRun: once { box.rest = try R1.turnOff(m.a, step, at: pt(6.9)) }
        case .afterRead:
            engine.afterQuestionsRead = {
                once {
                    if step == .markOnly {
                        box.returnedWhileHeld = forgetElsewhere(m.a.engine)
                        box.rest = { try R1.clear(m.a); R1.save(m.a, false, at: pt(7)) }
                    } else {
                        box.rest = try R1.turnOff(m.a, step, at: pt(7))
                    }
                }
            }
        case .local, .upload, .secondRun:
            let kind: ICloudSyncEngine.QuestionsCommit = point == .upload ? .upload : .local
            engine.beforeQuestionsCommit = { commit in
                guard commit == kind else { return }
                once { box.rest = try R1.turnOff(m.a, step, at: pt(7)) }
            }
        case .localChecked:
            engine.questionsCommitChecked = { commit in
                guard commit == .local else { return }
                once {
                    box.returnedWhileHeld = forgetElsewhere(m.a.engine)
                    box.rest = { try R1.clear(m.a); R1.save(m.a, false, at: pt(7)) }
                }
            }
        }
        var report = engine.run()
        if point == .secondRun { report = m.a.sync(at: pt(7.2)) }
        try #require(box.problem == nil, "setup: \(String(describing: box.problem))")
        if let held = box.returnedWhileHeld {
            #expect(held, "\(point): forgetQuestionsSeen() did not return while the run went on (the main thread would wait)")
        }
        let fileAfterRuns = R2.data(url)
        let uploadedInRuns = R1.icloudData(m.drive) != icloudBefore
        try box.rest()
        let fileDone = m.a.questions
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        var o = R2.Outcome(fileBefore: fileBefore, fileAfterRuns: fileAfterRuns, uploadedInRuns: uploadedInRuns, fileDone: fileDone,
                           fileLater: m.a.questions, uploadedEver: R1.icloudData(m.drive) != icloudBefore,
                           icloud: R1.icloudQuestions(m.drive), onB: m.b.questions, onAgain: [], called: box.done,
                           outcome: "\(report.outcome)")
        guard onAgain else { return o }
        R1.save(m.a, true, at: pt(10))
        m.a.ask("Asked after on", at: pt(10.5))
        m.a.sync(at: pt(11)); m.b.sync(at: pt(12)); m.b.sync(at: pt(12.5)); m.a.sync(at: pt(13))
        o.onAgain = [("A", m.a.questions), ("B", m.b.questions), ("iCloud", R1.icloudQuestions(m.drive))]
        return o
    }

    /// Round 2's checks; at `upload` and `localChecked` the `.local` write completes (ordered before the switch-off): A's
    /// file may hold the merge until the clear runs; nothing may go up.
    static func problems(_ o: R2.Outcome, _ point: Point, _ step: R1.Step) -> [String] {
        R2.problems(o, step, localWritten: point == .upload || point == .localChecked)
    }

    // MARK: (a) Between the run's read of the questions and its read of the marks (finding 1)

    @Test(arguments: R2.steps)
    func aSwitchOffAfterTheRunReadTheQuestionsHolds(_ step: R1.Step) throws {
        // Fails today (with the seam added and nothing else): the run reads the mark made after its read and deletes it;
        // its commits find no mark, the file as read (`markOnly`) and the config on: the merge is written and the secret
        // goes up. `markAndClear`: the file changed, both commits refuse, passes.
        let o = try Self.race(.afterRead, step, name: "h-a-\(step)")
        let found = Self.problems(o, .afterRead, step)
        #expect(found.isEmpty, "\(found.joined(separator: "; ")) (\(o.outcome))")
    }

    // MARK: (b, c) A commit past its checks (finding 2)

    /// The switch-off comes while the `.local` commit holds the lock past its checks: `forgetQuestionsSeen()` returns while
    /// the commit is held, the `.local` write completes, the `.upload` commit refuses; then the clear and the save: A's
    /// file empty, nothing went up, B never gets the secret.
    @Test func aSwitchOffWhileTheLocalCommitIsPastItsChecksStopsTheUpload() throws {
        let o = try Self.race(.localChecked, .markOnly, name: "h-b-local")
        let found = Self.problems(o, .localChecked, .markOnly)
        #expect(found.isEmpty, "\(found.joined(separator: "; ")) (\(o.outcome))")
    }

    /// The switch-off comes while the `.upload` commit holds the lock past its checks: `forgetQuestionsSeen()` returns while
    /// it is held, and the upload completes (ordered before the switch-off: the "off after the run" control). Then the
    /// clear and the save: A's file empty, and no later run changes iCloud's questions again.
    @Test func aSwitchOffWhileTheUploadIsPastItsChecksDoesNotWaitForIt() throws {
        let m = R1.macs("h-b-upload")
        let box = Box()
        var engine = m.a.engine
        engine.now = { pt(7) }
        engine.questionsCommitChecked = { commit in
            guard commit == .upload, !box.done else { return }
            box.done = true
            box.returnedWhileHeld = Self.forgetElsewhere(m.a.engine)
        }
        let report = engine.run()
        try #require(box.done, "setup: no upload commit (\(report.outcome))")
        #expect(box.returnedWhileHeld == true, "forgetQuestionsSeen() waited for the upload in progress")
        try R1.clear(m.a); R1.save(m.a, false, at: pt(7))
        let uploaded = R1.icloudData(m.drive)
        m.a.sync(at: pt(8)); m.b.sync(at: pt(8.5)); m.a.sync(at: pt(9))
        #expect(m.a.questions.isEmpty, "A: \(m.a.questions)")
        #expect(R1.icloudData(m.drive) == uploaded, "a run after the switch-off changed iCloud's questions: \(R1.icloudQuestions(m.drive))")
    }

    // MARK: (e) The mark's failure reported

    /// `forgetQuestionsSeen(marked:)` reports the mark written (nil) and a mark that couldn't be (A's folder read-only: an
    /// error), within 5 s, without the caller waiting for it.
    @Test func forgetQuestionsSeenReportsWhetherTheMarkWasWritten() throws {
        final class Result: @unchecked Sendable { var error: Error?; var called = 0 }
        let fm = FileManager.default
        for readOnly in [false, true] {
            let m = R1.macs("h-e-\(readOnly)")
            let result = Result(), done = DispatchSemaphore(value: 0)
            if readOnly { try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: m.a.dir.path) }
            m.a.engine.forgetQuestionsSeen(marked: { error in
                result.error = error
                result.called += 1
                done.signal()
            })
            let reported = done.wait(timeout: .now() + 5) == .success
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: m.a.dir.path)
            #expect(reported, "read-only \(readOnly): no report within 5 s")
            #expect((result.error != nil) == readOnly, "read-only \(readOnly): reported \(String(describing: result.error))")
            #expect(fm.fileExists(atPath: m.a.engine.forgottenURL.path) == !readOnly, "read-only \(readOnly): the mark")
            #expect(result.called <= 1, "reported \(result.called) times")
        }
    }

    // MARK: (f) 200 raced runs over every point

    /// Every point (and both steps where the point allows the clear), fixed order, fresh Macs each: 0 runs that upload a
    /// question, leave one in A's file, or bring one to B after the switch-off; `forgetQuestionsSeen` never waits.
    @Test func twoHundredRacedRunsOverEveryPointUploadAndWriteNothing() throws {
        // Fails today: `beforeRun`, `afterRead`/markOnly and `secondRun`.
        let cases: [(Point, R1.Step)] = Point.allCases.flatMap { point in
            point == .localChecked ? [(point, R1.Step.markOnly)] : R2.steps.map { (point, $0) }
        }
        var failed = 0
        var first: [String] = []
        for i in 0..<200 {
            let (point, step) = cases[i % cases.count]
            let found = Self.problems(try Self.race(point, step, name: "h-f-\(i)", onAgain: false), point, step)
            if !found.isEmpty {
                failed += 1
                if first.count < 4 { first.append("\(i) \(point)/\(step): \(found[0])") }
            }
        }
        #expect(failed == 0, "\(failed) of 200 raced runs wrote or uploaded a question after the switch-off (first: \(first))")
    }
}
