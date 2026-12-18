import Foundation
import Testing
@testable import AllInOneIMECore

/// The independent review of PR #18, finding "Sync can move a freshly saved question history aside"
/// (ICloudSyncEngine+Questions.swift:47), written by a separate agent (AGENTS.md rules 11, 19 and 20): the implementer
/// never edits this file; if a test looks wrong, say so in the PR.
///
/// A sync run reads this Mac's questions file under `QuestionHistory.fileLock`, lets the lock go, and, when the bytes
/// aren't a questions file, moves the file aside (`folder.setAside`) without the lock and without looking at it again. A
/// question saved in between (`QuestionHistory.update`, as `@question` records one) finds the same bad bytes, sets them
/// aside itself and writes a new file with the question. The run then moves that new file aside as if it were the bad
/// one: the question is gone from the recent questions, and no later run puts it up.
///
/// What must happen, from the rule every other change of the run follows (`commitQuestions`): the run moves this Mac's
/// file only while it is still byte for byte what the run read, deciding under the file's lock; otherwise it moves
/// nothing and waits, and the next run syncs the question.
///
/// The window is reached through the engine's seam `beforeQuestionsCommit`, which today the run calls only before a
/// merge's commits, never before it sets the file aside: no seam reaches the window, and this test fails today saying so.
/// The smallest seam it needs: the run calls `beforeQuestionsCommit` (any `QuestionsCommit`; a case of its own such as
/// `.setAside` reads best) on its own thread after it read the file and found it isn't a questions file, before it takes
/// the lock to move it, as it does before each commit. The test acts at the run's first call, whatever its kind. Through
/// the sync review's rig (`ProbeWorld`, `ProbeMac`); temporary folders only.
@Suite(.serialized)
struct Quality079QuestionsSetAsideRaceAcceptanceTests {
    typealias Box<T> = ICloudSyncQuestionsRaceTests.Box<T>

    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let cutOff = Data("{ \"entries\": [ cut off".utf8)
    static let asked = "Quokka asked during the sync"

    /// iCloud's questions.json, as its questions.
    static func uploaded(_ mac: ProbeMac) -> [String] {
        let url = mac.engine.folder.url.appendingPathComponent(ICloudSync.questionsFile)
        return (try? Data(contentsOf: url)).flatMap(ICloudSyncEngine.decodedQuestions)?.history.entries.map(\.question) ?? []
    }

    /// The files set aside beside this Mac's questions file ("questions (unreadable …).json"), by name, with their bytes.
    static func setAside(_ mac: ProbeMac) -> [(name: String, data: Data)] {
        let stem = mac.engine.questionsURL.deletingPathExtension().lastPathComponent + " (unreadable "
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: mac.dir.path)) ?? []).filter { $0.hasPrefix(stem) }.sorted()
        return names.map { ($0, (try? Data(contentsOf: mac.dir.appendingPathComponent($0))) ?? Data()) }
    }

    @Test func aQuestionSavedBetweenTheRunsReadAndItsSetAsideIsKeptAndSynced() throws {
        // Fails today: the run never calls `beforeQuestionsCommit` before it sets the file aside, so the window can't be
        // reached (ICloudSyncEngine+Questions.swift:45-49). With that seam and no fix, it fails for the finding's reason:
        // `folder.setAside` (line 47) moves the file the save wrote, and the question is gone here and never put up.
        let world = ProbeWorld()
        let a = ProbeMac("q079-setaside-race-A", in: world, drive: world.drive("q079-questions-setaside-race")) { $0.iCloudSync = Self.on }
        a.ask("Quokka earlier", at: pt(1))
        a.sync(at: pt(2))
        try #require(Self.uploaded(a) == ["Quokka earlier"], "the premise: A's question is in iCloud (\(Self.uploaded(a)))")
        let url = a.engine.questionsURL
        try Self.cutOff.write(to: url)  // not a questions file: a run sets it aside, and so does a question saved

        // The run, held at its first seam; the question saved then, as `@question` saves one (on the file's queue).
        var engine = a.engine
        engine.now = { pt(3) }
        let called = Box(false), inTime = Box(false), atSeam = Box<Data?>(nil), saved = Box<Result<String?, Error>?>(nil)
        let done = DispatchSemaphore(value: 0)
        engine.beforeQuestionsCommit = { _ in
            guard !called.value else { return }
            called.value = true
            atSeam.value = try? Data(contentsOf: url)
            QuestionHistory.updateLater(at: url, { $0.record(.init(question: Self.asked, answer: "an answer", date: pt(3))) }) { result in
                saved.value = result.map { $0.setAside }
                done.signal()
            }
            // A run holding the file's lock here would keep the save waiting: the test then fails, it doesn't hang.
            // swiftlint:disable:next blocking_call
            inTime.value = done.wait(timeout: .now() + 5) == .success
        }
        let report = engine.run()
        try #require(called.value, """
            the run never called `beforeQuestionsCommit` before setting A's file aside (\(report.outcome), set aside: \
            \(report.questionsSetAside ?? "nothing")): no seam reaches the window between its read of the file and its move
            """)
        if !inTime.value {
            // swiftlint:disable:next blocking_call
            _ = done.wait(timeout: .now() + 5)  // the late save done before the test looks or ends
        }
        try #require(inTime.value, "the question's save waited for the run: the run held the file's lock at its seam")
        try #require(atSeam.value == Self.cutOff, "the run's seam came after it moved A's file: \(atSeam.value.map { "\($0.count) bytes" } ?? "no file")")
        let aside = try #require(try saved.value?.get(), "the premise: the save set the cut-off file aside itself (\(String(describing: saved.value)))")

        // A's recent questions: the one saved, in A's file; the cut-off bytes kept aside once, as the save named them.
        let files = Self.setAside(a)
        let holding = files.filter { ICloudSyncEngine.decodedQuestions($0.data) != nil }.map { $0.name }
        #expect(a.questions == [Self.asked], "the question saved during the run is gone from A's recent questions: \(a.questions); set aside: \(holding)")
        #expect(holding.isEmpty, "the run moved aside the file the save wrote: \(holding)")
        #expect(files.map { $0.name } == [aside] && files.map { $0.data } == [Self.cutOff],
                "set aside: \(files.map { $0.name }), expected the cut-off bytes once, as \(aside)")
        #expect(report.questionsSetAside == nil, "the run says it set A's file aside: \(report.questionsSetAside ?? "")")
        #expect(report.waitingFor.contains(.recentQuestions),
                "A's file changed after the run read it: the run waits (\(report.outcome), \(report.waitingFor))")

        // The next run, nothing in its way: the question goes up, and nothing synced before is lost.
        let next = a.sync(at: pt(4))
        #expect(next.outcome == .synced, "the next run: \(next.outcome)")
        #expect(Set(Self.uploaded(a)) == [Self.asked, "Quokka earlier"], "iCloud: \(Self.uploaded(a))")
        #expect(Set(a.questions) == [Self.asked, "Quokka earlier"], "A: \(a.questions)")
    }
}
