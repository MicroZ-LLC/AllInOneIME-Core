import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan rows 2 and 9, round 2: reproductions of the outside review of the store fixes
/// (row2/review-gpt.md), findings 1, 2, 3 and 5, for the iCloud sync. Through the sync review's rig (`ProbeWorld`,
/// `ProbeMac`: each Mac's own files and clock, one shared temporary "iCloud Drive").
///
/// What the user does while a run is going on is put at a point of the run by the engine's own seams, never by time:
/// - before the run reads the questions: inside its config write (`ICloudSyncEngine.writeConfig`, which a run calls once a
///   value came in from another Mac, after it read the config and before it reads the questions);
/// - between its read of the questions and its write: the questions file's lock (`QuestionHistory.fileLock`) held from
///   before the run starts, and a set-aside mark next to the file that the run deletes only after it read the file.
@Suite(.serialized)
struct Quality079Round2SyncAcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)

    final class Hook: @unchecked Sendable {
        var called = false
        var problem: Error?
    }

    /// `engine` run on another thread; `during` done once it has read the questions file and before it writes it (the
    /// lock held meanwhile, `during` too: it writes the file directly, as a change under the lock does).
    static func run(_ engine: ICloudSyncEngine, during: () throws -> Void) throws -> ICloudSyncEngine.Report? {
        let url = engine.questionsURL
        let mark = QuestionHistory.setAsideMark(of: url)
        try Data("2027-01-15T08:00:00Z".utf8).write(to: mark)
        QuestionHistory.fileLock.lock()
        var locked = true
        defer { if locked { QuestionHistory.fileLock.unlock() } }
        let outcome = Quality079QuestionsOffAcceptanceTests.Outcome()
        DispatchQueue.global().async {
            outcome.report = engine.run()
            outcome.finished.signal()
        }
        let deadline = Date().addingTimeInterval(30)
        while FileManager.default.fileExists(atPath: mark.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.002)
        }
        try #require(!FileManager.default.fileExists(atPath: mark.path), "the run never read the questions file")
        try during()
        QuestionHistory.fileLock.unlock()
        locked = false
        try #require(outcome.finished.wait(timeout: .now() + 60) == .success, "the run didn't finish")
        return outcome.report
    }

    /// "Remember recent questions" turned off as Settings does it: the switch saved, the deletion marked as no Clear,
    /// the file cleared under its lock (`QuestionHistoryStore.clear`).
    static func turnRememberOff(_ mac: ProbeMac, at date: Date) throws {
        mac.edit(at: date) { $0.rememberQuestions = false }
        mac.engine.forgetQuestionsSeen()
        try QuestionHistory.update(at: mac.engine.questionsURL) { $0 = QuestionHistory() }
    }

    // MARK: Finding 2: Remember turned off before the run reads the questions

    /// A synced Mac; the run has read the config (Remember on) when the user turns Remember off, before the run reads the
    /// questions. When the run ends, none of the questions is in this Mac's file.
    @Test func rememberTurnedOffBeforeTheRunReadsTheQuestionsLeavesNoneInTheFile() throws {
        // Fails today: the run reads the cleared file as no questions and takes the forgotten mark away
        // (ICloudSyncEngine+Questions.swift:30-46); writeMerge's checks (:99-100, QuestionHistory.swift:167-176) then see
        // neither the mark nor a question gone, and iCloud's questions are written into the file.
        let world = ProbeWorld()
        let drive = world.drive("quality079-r2-off-before")
        let a = ProbeMac("q079-r2A", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-r2B", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("Secret one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.edit(at: pt(4)) { $0.maxTokens = 3333 }  // a value coming in: A's run writes its config
        b.sync(at: pt(5))
        try Self.checkOffBeforeRead(a, at: pt(6))
    }

    /// The same on this Mac's first sync (no sync record yet).
    @Test func rememberTurnedOffBeforeTheFirstSyncReadsTheQuestionsLeavesNoneInTheFile() throws {
        // Fails today: as above; and `forgetQuestionsSeen` (ICloudSyncEngine.swift:458-461) writes no mark without a record.
        let world = ProbeWorld()
        let drive = world.drive("quality079-r2-off-first")
        let b = ProbeMac("q079-r2B", in: world, drive: drive) {
            $0.iCloudSync = Self.questionsOn
            $0.customCommands = [probeCommand("alpha")]
        }
        b.ask("Asked on B", at: pt(1))
        b.sync(at: pt(2))
        let a = ProbeMac("q079-r2A", in: world, drive: drive) {
            $0.iCloudSync = Self.questionsOn
            $0.customCommands = [probeCommand("beta")]  // merged with B's in the join: A's run writes its config
        }
        a.ask("Secret one", at: pt(3))
        try Self.checkOffBeforeRead(a, at: pt(4))
    }

    static func checkOffBeforeRead(_ a: ProbeMac, at date: Date) throws {
        var engine = a.engine
        engine.now = { date }
        let hook = Hook()
        engine.writeConfig = { config, old, keys, url in
            if !hook.called {
                hook.called = true
                do { try Self.turnRememberOff(a, at: date) } catch { hook.problem = error }
            }
            return try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run wrote no config (\(report.outcome))")
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        #expect(!a.config.rememberQuestions, "setup: Remember is off")
        #expect(a.questions.isEmpty, "Remember turned off during the run, but the file has \(a.questions) (\(report.outcome))")
    }

    // MARK: Finding 3: Clear, then the same question asked again, while a run merges

    /// The run read the questions; the user clears them and asks one of them again before it writes. When the run ends,
    /// the file has only the question asked after the Clear: none from before it (this Mac's or iCloud's).
    @Test func aClearDuringARunThenTheSameQuestionAskedAgainBringsNothingBack() throws {
        // Fails today: the question asked again is in the file, so `lost` (QuestionHistory.swift:180-185) finds nothing
        // gone; no forgotten mark is written by a Clear; the merge `keeping` it (:158-161) writes B's question back.
        let world = ProbeWorld()
        let drive = world.drive("quality079-r2-clear")
        let a = ProbeMac("q079-r2A", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-r2B", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("Same question", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        var engine = a.engine
        engine.now = { pt(6) }
        let url = a.engine.questionsURL
        let report = try Self.run(engine) {
            _ = try QuestionHistory().write(to: url)  // Clear (its record, `recordQuestionsClear`, is queued behind the run)
            var again = QuestionHistory()
            again.record(.init(question: "Same question", answer: "the answer after the Clear", date: pt(6.5)))
            _ = try again.write(to: url)
        }
        let left = QuestionHistory.load(from: url).entries
        #expect(left.map(\.question) == ["Same question"] && left.first?.answer == "the answer after the Clear",
                "after the Clear the file has \(left.map { "\($0.question) (\($0.answer))" }) (\(String(describing: report?.outcome)))")
    }

    // MARK: Finding 5: an unreadable jargon list stops no other sync

    /// The jargon list can't be read on A for a while. A custom command B added still arrives on A meanwhile, and a command
    /// A adds later does not delete B's.
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func anUnreadableJargonListStopsNoCustomCommandFromArriving() throws {
        // Fails today: ICloudSyncEngine.localJargon (ICloudSyncEngine.swift:422-432) takes the whole jargon category out of
        // the run, and the custom commands are in it (ICloudSync.swift:102).
        let world = ProbeWorld()
        let drive = world.drive("quality079-r2-commands")
        let a = ProbeMac("q079-r2A", in: world, drive: drive), b = ProbeMac("q079-r2B", in: world, drive: drive)
        a.jargon("term-on-A\n", at: pt(0))
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        b.edit(at: pt(4)) { $0.customCommands.append(probeCommand("fromB")) }
        b.sync(at: pt(5))
        let jargon = a.dir.appendingPathComponent("jargon.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: jargon.path)
        try #require(!FileManager.default.isReadableFile(atPath: jargon.path), "setup: the 000 file is readable")
        let report = a.sync(at: pt(6))
        #expect(a.commands.contains("fromB"), "B's command didn't arrive while A's jargon list was unreadable (\(a.commands); \(report.outcome))")
        Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir)
        a.edit(at: pt(7)) { $0.customCommands.append(probeCommand("fromA")) }
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10))
        #expect(a.commands.contains("fromA") && a.commands.contains("fromB"), "A: \(a.commands)")
        #expect(b.commands.contains("fromA") && b.commands.contains("fromB"), "B: \(b.commands)")
    }

    // MARK: Finding 1 for the jargon list: a folder that can't be listed is not a missing list

    /// A joins sync while the folder of its jargon list (one the user picked) can't be searched; access returns before
    /// the run writes. The list is not taken for missing: A's own terms are still in its file, or set aside beside it.
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 folder (root): the case can't be made"))
    func aJargonListWhoseFolderCannotBeListedIsNotReplacedOnceAccessReturns() throws {
        // Fails today: StoreFile.read (StoreFile.swift:24-26) takes the failed read for `.missing` (`fileExists` is false
        // when the folder can't be searched); the join takes iCloud's list and writes it (ICloudSyncEngine.swift:329-333).
        let world = ProbeWorld()
        let drive = world.drive("quality079-r2-jargon-folder")
        let b = ProbeMac("q079-r2B", in: world, drive: drive) { $0.customCommands = [probeCommand("alpha")] }
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        let words = world.root.appendingPathComponent("words-of-A", isDirectory: true)
        try FileManager.default.createDirectory(at: words, withIntermediateDirectories: true)
        let url = words.appendingPathComponent("jargon.txt")
        let mine = Data("mine-on-A: a term only this Mac has\n".utf8)
        try mine.write(to: url)
        let a = ProbeMac("q079-r2A", in: world, drive: drive) {
            $0.jargonFile = url.path
            $0.customCommands = [probeCommand("beta")]  // merged with B's in the join: A's run writes its config
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: words.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the list is readable")
        var engine = a.engine
        engine.now = { pt(2) }
        let hook = Hook()
        engine.writeConfig = { config, old, keys, configURL in
            hook.called = true
            Quality079StoresAcceptanceTests.Place.allowAll(in: words)  // access returns
            return try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: configURL)
        }
        let report = engine.run()
        Quality079StoresAcceptanceTests.Place.allowAll(in: words)
        try #require(hook.called, "setup: the run wrote no config (\(report.outcome))")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let names = (try? FileManager.default.contentsOfDirectory(atPath: words.path)) ?? []
        let aside = names.contains { (try? Data(contentsOf: words.appendingPathComponent($0))) == mine }
        #expect(text.contains("mine-on-A") || aside, "A's own jargon list was replaced by iCloud's: \(text) (\(names); \(report.outcome))")
    }
}
