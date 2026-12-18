import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, the independent review of PR #4 ("A questions file that is only unreadable (not damaged) is
/// still moved aside by a sync run"), written by a separate agent (AGENTS.md rules 11 and 20): the implementer never edits
/// this file; if a test looks wrong, say so in the PR.
///
/// PR #4's rule (`StoreFile.Found.unreadable`): a store file that is there but cannot be read (permissions, an I/O error,
/// maybe for a moment only) is never written over or moved; the product works without it, and it is tried again next
/// time. The learned store and the jargon list follow it. The recent questions don't: `syncQuestions` treats `.unreadable`
/// as it treats bytes that don't decode (sets the file aside, forgets the questions seen, skips), and so does
/// `QuestionHistory.write` (`setAsideIfUnreadable` moves the file and writes the new question in its place), which every
/// question asked goes through (`update`). The user's recent questions vanish from the app after a momentary read error.
///
/// What must happen, from that rule:
/// - Unreadable (the transient read error is a file with permissions 000, as PR #4's own tests make it): the file stays
///   where it is with its bytes, nothing is set aside or marked beside it, nothing of it is uploaded, no Clear is told
///   from it, and the sync says it waits for the questions (as for the jargon list). A question recorded meanwhile is not
///   written over it (the write fails, or does nothing). Readable again, it is used: the next run merges and uploads it.
/// - Invalid JSON (read, but not a questions file): as PR #4 decided for the bytes of the other stores that don't decode
///   (`StoreFile.Found.undecodable`, the learned store: "set aside beside it (kept) and the store starts empty"), set
///   aside, bytes kept under the new name; the sync names it (`questionsSetAside`) and a recorded question starts a new
///   file. Must not change.
/// Through the sync review's rig (`ProbeWorld`, `ProbeMac`); temporary folders only.
@Suite(.serialized)
struct Quality079QuestionsUnreadableAcceptanceTests {
    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)

    /// Every file in `folder` but `except`, by name.
    static func others(in folder: URL, except: String) -> [String] {
        Quality079StoresAcceptanceTests.Place.allowAll(in: folder)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0 != except }.sorted()
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aSyncRunLeavesAnUnreadableQuestionsFileWhereItIsAndUsesItOnceReadable() throws {
        // Fails today: syncQuestions (ICloudSyncEngine+Questions.swift:41-46) sets the file aside for `.unreadable` too.
        let world = ProbeWorld()
        let drive = world.drive("q079-questions-unreadable")
        let a = ProbeMac("q079qu-A", in: world, drive: drive) { $0.iCloudSync = Self.on }
        let b = ProbeMac("q079qu-B", in: world, drive: drive) { $0.iCloudSync = Self.on }
        b.ask("Quokka from B", at: pt(1))
        b.sync(at: pt(2))
        a.ask("Quokka from A", at: pt(3))
        a.sync(at: pt(4))
        b.sync(at: pt(5))
        try #require(a.questions.count == 2 && b.questions.count == 2, "the premise: both Macs have both (\(a.questions), \(b.questions))")
        a.ask("Quokka only on A", at: pt(6))  // not up yet
        let url = a.engine.questionsURL
        let mine = try Data(contentsOf: url)
        let icloud = drive.appendingPathComponent("AllInOneIME").appendingPathComponent(ICloudSync.questionsFile)
        let up = try Data(contentsOf: icloud)
        let cleared = a.state.questionsCleared
        // The questions A's record has seen (the review of PR #18): the recovery run below passes even if the waiting
        // run emptied them, since both files still hold every question synced before; so they are compared right after.
        let seen = a.state.questionsSeen
        try #require(!seen.isEmpty, "the premise: A's record has seen the synced questions")
        let preFiles = Self.others(in: a.dir, except: url.lastPathComponent)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the 000 file is readable")

        let report = a.sync(at: pt(7))
        let files = Self.others(in: a.dir, except: url.lastPathComponent)
        #expect((try? Data(contentsOf: url)) == mine, "A's questions file, unreadable for a moment, was moved or rewritten (\(files))")
        #expect(files == preFiles, "something was set aside or marked beside it: \(files)")
        #expect(report.questionsSetAside == nil, "the run says it set the file aside: \(report.questionsSetAside ?? "")")
        #expect(report.waitingFor.contains(.recentQuestions), "the run doesn't say it waits for the questions (\(report.outcome), \(report.waitingFor))")
        #expect((try? Data(contentsOf: icloud)) == up, "iCloud's questions changed in a run that couldn't read this Mac's")
        #expect(a.state.questionsCleared == cleared, "a Clear was told from the unreadable file")
        #expect(a.state.questionsSeen == seen, "the questions A's record has seen changed in the run that waited: \(a.state.questionsSeen.count) of \(seen.count)")

        // Readable again: the next run merges it and puts A's new question up; nothing was lost on either Mac.
        let next = a.sync(at: pt(8))
        b.sync(at: pt(9))
        #expect(next.outcome == .synced, "the next run, with the file readable: \(next.outcome)")
        #expect(Set(a.questions) == ["Quokka from A", "Quokka from B", "Quokka only on A"], "A: \(a.questions)")
        #expect(Set(b.questions) == ["Quokka from A", "Quokka from B", "Quokka only on A"], "B: \(b.questions)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aQuestionAskedWhileTheFileIsUnreadableIsNotWrittenOverIt() throws {
        // Fails today: update → writeHeld → setAsideIfUnreadable (QuestionHistory.swift:172-183) marks and moves the file,
        // then writes a file with only the new question in its place.
        let place = try Quality079StoresAcceptanceTests.Place()
        let url = place.folder.appendingPathComponent("recent-questions.json")
        var history = QuestionHistory()
        history.record(.init(question: "Quokka earlier", answer: "an answer", date: pt(1)))
        try history.write(to: url)
        let mine = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the 000 file is readable")

        let outcome = Result { try QuestionHistory.update(at: url) { $0.record(.init(question: "Quokka now", answer: "an answer", date: pt(2))) } }
        let files = Self.others(in: place.folder, except: url.lastPathComponent)
        #expect((try? Data(contentsOf: url)) == mine, "the unreadable questions file was moved or written over (\(outcome); \(files))")
        #expect(files.isEmpty, "something was set aside or marked beside it: \(files)")
        if case let .success(written) = outcome { #expect(written.setAside == nil, "update says it set the file aside") }
        // Readable again: the user's questions are there.
        #expect(QuestionHistory.load(from: url).entries.map(\.question).contains("Quokka earlier"))
    }

    /// A change that removes one question (what deleting a row of the recent questions does), made while the file is
    /// unreadable, doesn't remove the file: the change is made on what `load` gives (nothing), and an empty history
    /// deletes the file (`writeHeld`), so every other question would go with it.
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func removingOneQuestionWhileTheFileIsUnreadableDoesNotDeleteTheFile() throws {
        // Fails today: update loads an empty history from the unreadable file, and writeHeld removes the file.
        let place = try Quality079StoresAcceptanceTests.Place()
        let url = place.folder.appendingPathComponent("recent-questions.json")
        var history = QuestionHistory()
        history.record(.init(question: "Quokka one", answer: "an answer", date: pt(1)))
        history.record(.init(question: "Quokka two", answer: "an answer", date: pt(2)))
        try history.write(to: url)
        let mine = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the 000 file is readable")

        let outcome = Result { try QuestionHistory.update(at: url) { history in history = QuestionHistory(entries: history.entries.filter { entry in entry.question != "Quokka one" }) } }
        let files = Self.others(in: place.folder, except: url.lastPathComponent)
        #expect((try? Data(contentsOf: url)) == mine, "the unreadable questions file was removed or written over (\(outcome); \(files))")
        #expect(QuestionHistory.load(from: url).entries.map(\.question).contains("Quokka two"), "the other question is gone")
    }

    /// Must not change (passes today): a questions file whose bytes aren't a questions file is set aside by a sync run,
    /// named in the report, its bytes kept beside it; iCloud's questions aren't touched by it.
    @Test func aSyncRunSetsAsideAQuestionsFileThatIsNotJSON() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-questions-garbage")
        let a = ProbeMac("q079qg-A", in: world, drive: drive) { $0.iCloudSync = Self.on }
        a.ask("Quokka from A", at: pt(1))
        a.sync(at: pt(2))
        let url = a.engine.questionsURL
        let garbage = Data("{ \"entries\": [ cut off".utf8)
        try garbage.write(to: url)

        let report = a.sync(at: pt(3))
        let name = try #require(report.questionsSetAside, "the run doesn't say it set the file aside (\(report.outcome))")
        #expect((try? Data(contentsOf: a.dir.appendingPathComponent(name))) == garbage, "the bytes aren't kept under \(name)")
        #expect(!FileManager.default.fileExists(atPath: url.path) || (try? Data(contentsOf: url)) != garbage, "still in place")
    }

    /// Must not change (passes today): a question recorded over a file that is not JSON sets it aside (kept) and starts
    /// a new file with the question.
    @Test func aQuestionAskedOverAFileThatIsNotJSONSetsItAsideAndStartsANewFile() throws {
        let place = try Quality079StoresAcceptanceTests.Place()
        let url = place.folder.appendingPathComponent("recent-questions.json")
        let garbage = Data("{ \"entries\": [ cut off".utf8)
        try garbage.write(to: url)
        let written = try QuestionHistory.update(at: url) { $0.record(.init(question: "Quokka now", answer: "an answer", date: pt(2))) }
        let name = try #require(written.setAside, "not set aside")
        #expect((try? Data(contentsOf: place.folder.appendingPathComponent(name))) == garbage, "the bytes aren't kept under \(name)")
        #expect(QuestionHistory.load(from: url).entries.map(\.question) == ["Quokka now"])
    }
}
