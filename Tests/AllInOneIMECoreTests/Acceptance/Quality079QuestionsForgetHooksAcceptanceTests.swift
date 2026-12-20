import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsForgetHooksAcceptanceTests {
    typealias R1 = Quality079QuestionsForgetAcceptanceTests
    typealias R2 = Quality079QuestionsForgetRound2AcceptanceTests
    static let secret = R1.secret

    enum Point: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case beforeRun
        case afterRead
        case local, upload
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

    static func forgetElsewhere(_ engine: ICloudSyncEngine) -> Bool {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            engine.forgetQuestionsSeen()
            done.signal()
        }
        return done.wait(timeout: .now() + 5) == .success
    }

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

    static func problems(_ o: R2.Outcome, _ point: Point, _ step: R1.Step) -> [String] {
        R2.problems(o, step, localWritten: point == .upload || point == .localChecked)
    }

    @Test(arguments: R2.steps)
    func aSwitchOffAfterTheRunReadTheQuestionsHolds(_ step: R1.Step) throws {
        let o = try Self.race(.afterRead, step, name: "h-a-\(step)")
        let found = Self.problems(o, .afterRead, step)
        #expect(found.isEmpty, "\(found.joined(separator: "; ")) (\(o.outcome))")
    }

    @Test func aSwitchOffWhileTheLocalCommitIsPastItsChecksStopsTheUpload() throws {
        let o = try Self.race(.localChecked, .markOnly, name: "h-b-local")
        let found = Self.problems(o, .localChecked, .markOnly)
        #expect(found.isEmpty, "\(found.joined(separator: "; ")) (\(o.outcome))")
    }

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

    @Test func twoHundredRacedRunsOverEveryPointUploadAndWriteNothing() throws {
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
