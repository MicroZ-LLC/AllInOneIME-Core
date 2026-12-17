import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, rows 2 and 9, round 4: reproductions of the second outside review of the store fixes
/// (row2/review2-gpt.md), findings 1, 2, 3, 4, 6, 8 and 12. Each states what the user must see; the user acts at the
/// engine's seams on the run's own thread (`beforeQuestionsCommit`), nothing waits and the test holds no lock. Through the
/// sync review's rig (`ProbeWorld`, `ProbeMac`) and temporary folders.
@Suite(.serialized)
struct Quality079Round4AcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)
    typealias Hook = Quality079Round2SyncAcceptanceTests.Hook

    /// Two Macs syncing the recent questions through one temporary "iCloud Drive".
    static func twoMacs(_ world: ProbeWorld, _ name: String) -> (a: ProbeMac, b: ProbeMac, drive: URL) {
        let drive = world.drive(name)
        let a = ProbeMac("q079-r4A", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-r4B", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        return (a, b, drive)
    }

    /// `engine` run at `date`, `act` done just before its first commit of questions, whatever kind.
    static func run(_ mac: ProbeMac, at date: Date, act: @escaping () throws -> Void) throws -> ICloudSyncEngine.Report {
        var engine = mac.engine
        engine.now = { date }
        let hook = Hook()
        engine.beforeQuestionsCommit = { _ in
            guard !hook.called else { return }
            hook.called = true
            do { try act() } catch { hook.problem = error }
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run had no questions to commit (\(report.outcome))")
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        return report
    }

    /// Clear, as Settings does it (`QuestionHistoryStore.clear`: none written, under the file's lock).
    static func clear(_ mac: ProbeMac) throws {
        try QuestionHistory.update(at: mac.engine.questionsURL) { $0 = QuestionHistory() }
    }

    // MARK: Finding 1: a Clear during a run survives a quit

    /// A Clear during a run (the run then waits), and the app quits before the Clear's own record is made (it is queued
    /// behind the run in the app). After relaunch no run brings the cleared questions back, and the Clear reaches iCloud.
    @Test func aClearDuringARunSurvivesAQuitBeforeItsRecordIsMade() throws {
        // Fails today: a run that sees the deletion keeps no questions as seen (ICloudSyncEngine+Questions.swift:124-129,
        // `deletedMeanwhile`), so with no recorded Clear the next run infers none and merges iCloud's questions back.
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-quit")
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        a.ask("Private on A", at: pt(6))
        let cleared: Set = ["Shared one", "Asked on B", "Private on A"]
        _ = try Self.run(a, at: pt(7)) { try Self.clear(a) }
        // Quit here: the Clear's record is never made. Relaunch: a new engine over the same files.
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10))
        #expect(Set(a.questions).isDisjoint(with: cleared), "after relaunch A has \(a.questions) back")
        #expect(Set(b.questions).isDisjoint(with: cleared), "the Clear didn't reach B: \(b.questions)")
    }

    // MARK: Finding 2: a Clear and a question dated by another Mac's clock

    /// B's clock is ahead: its question is dated after A's Clear. A Clear that interrupted a run, its record made as the
    /// app makes it: the question asked on B before the Clear stays cleared on both Macs.
    @Test func aClearThatInterruptedARunKeepsAQuestionDatedByAFastClockCleared() throws {
        // Fails today: the interrupted run keeps no questions as seen (`deletedMeanwhile`, ICloudSyncEngine+Questions.swift:
        // 124-129), so the next run has only the Clear's time (A's clock) to go by (+Questions.swift:77-79) and B's
        // question, dated later, comes back. A Clear between runs is inferred from the questions seen (:53-57) and holds.
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-skew")
        b.ask("From B's fast clock", at: pt(20))
        b.sync(at: pt(20)); a.sync(at: pt(2)); b.sync(at: pt(21))
        #expect(a.questions == ["From B's fast clock"], "setup")
        a.ask("Private on A", at: pt(3))
        _ = try Self.run(a, at: pt(4)) { try Self.clear(a) }
        a.engine.recordQuestionsClear(at: pt(4))  // the Clear's record, made after the run as the app makes it
        a.sync(at: pt(5)); b.sync(at: pt(22)); a.sync(at: pt(6))
        #expect(!a.questions.contains("From B's fast clock") && !a.questions.contains("Private on A"), "A: \(a.questions)")
        #expect(!b.questions.contains("From B's fast clock"), "B: \(b.questions)")
    }

    // MARK: Finding 3: a deletion that can't be recorded

    enum TokenFailure: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// No deletion recorded before; the record can't be made (a directory stands where it goes: as a full disk).
        case noneBefore
        /// An earlier deletion recorded; the new one can't replace it (the record made immutable: as a full disk).
        case earlierOne
        var testDescription: String { rawValue }
    }

    /// A Clear while a run goes on, when the deletion can't be recorded (a full disk) but the questions file goes: the run
    /// commits no questions, so none of the cleared ones is back in the file. No deletion recorded before.
    @Test func whenTheFirstDeletionCannotBeRecordedARunGoingOnCommitsNoQuestions() throws {
        // Fails today: the deletion's record is written with `try?` (QuestionHistory.swift:128) and read with `try?`
        // (:190-191): a record that couldn't be made reads as none, as it was when the run began, so its check passes.
        try Self.checkTokenFailure(.noneBefore)
    }

    /// The same with an earlier deletion recorded, which the new one can't replace.
    @Test(.enabled(if: Self.hasImmutableFlag, "no immutable file flag on this platform: the case can't be made"))
    func whenALaterDeletionCannotBeRecordedARunGoingOnCommitsNoQuestions() throws {
        // Fails today: as above; the record that couldn't be replaced reads as the one the run began with.
        try Self.checkTokenFailure(.earlierOne)
    }

    #if canImport(Darwin)
    static let hasImmutableFlag = true
    #else
    static let hasImmutableFlag = false
    #endif

    static func checkTokenFailure(_ failure: TokenFailure) throws {
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-token-\(failure)")
        let url = a.engine.questionsURL
        let token = QuestionHistory.deletionsURL(of: url)
        switch failure {
        case .noneBefore:
            try FileManager.default.createDirectory(at: token, withIntermediateDirectories: true)
        case .earlierOne:
            try Data("an earlier deletion".utf8).write(to: token)
        }
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        if failure == .earlierOne {
            try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: token.path)
        }
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: token.path) }
        _ = try Self.run(a, at: pt(6)) {
            try Self.clear(a)
            #expect(!FileManager.default.fileExists(atPath: url.path), "setup: the Clear removed the file")
        }
        #expect(a.questions.isEmpty, "the deletion couldn't be recorded, and the run wrote the questions back: \(a.questions)")
    }

    // MARK: Finding 4: a run that first looks while a Clear is half done

    /// A Clear records its deletion and then removes the file. A run takes its first look between the two (the deletion
    /// recorded, the questions still there), and commits after the Clear is done: it brings nothing back.
    @Test func aRunThatFirstLooksAtAHalfDoneClearBringsNothingBack() throws {
        // Fails today: the run reads the deletion's record as it begins (ICloudSyncEngine.swift:98) and the questions
        // after; both later checks (QuestionHistory.swift:179, ICloudSyncEngine+Questions.swift:107) compare with that
        // record, which the Clear doesn't change again, so the merge is written back.
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-half")
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        let url = a.engine.questionsURL
        // The Clear's first step, as `QuestionHistory.write` makes it: a new deletion recorded beside the file.
        try Data(UUID().uuidString.utf8).write(to: QuestionHistory.deletionsURL(of: url))
        // The run's first look; then, before it commits, the Clear's second step: the file goes.
        _ = try Self.run(a, at: pt(6)) { try FileManager.default.removeItem(at: url) }
        #expect(a.questions.isEmpty, "a run that saw the Clear half done wrote the questions back: \(a.questions)")
    }

    // MARK: Finding 6: a command deleted on the other Mac, while this Mac's jargon list is unreadable

    /// A joins while its jargon list can't be read, and gets B's command; B deletes it. The command stays deleted on both
    /// Macs, while A's list is still unreadable and after it is readable again.
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aCommandDeletedOnTheOtherMacStaysDeletedWhateverTheJargonListsState() throws {
        // Fails today: with the list unreadable the jargon category waits and never counts as joined
        // (ICloudSyncEngine.swift:407-409), so each run joins the commands again: a merge, which brings B's deleted
        // command back here and uploads it (ICloudSync.swift:520-528).
        let world = ProbeWorld()
        let drive = world.drive("quality079-r4-commands")
        let b = ProbeMac("q079-r4B", in: world, drive: drive) { $0.customCommands = [probeCommand("fromB")] }
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        let a = ProbeMac("q079-r4A", in: world, drive: drive)
        let jargon = a.dir.appendingPathComponent("jargon.txt")
        try Data("mine-on-A\n".utf8).write(to: jargon)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: jargon.path)
        try #require(!FileManager.default.isReadableFile(atPath: jargon.path), "setup: the 000 file is readable")
        a.sync(at: pt(2))
        #expect(a.commands.contains("fromB"), "setup: B's command arrived (\(a.commands))")
        b.edit(at: pt(3)) { $0.customCommands.removeAll { $0.name == "fromB" } }
        b.sync(at: pt(4))
        a.sync(at: pt(5)); b.sync(at: pt(6))
        #expect(!a.commands.contains("fromB") && !b.commands.contains("fromB"),
                "with A's list unreadable, B's deleted command is back: A \(a.commands), B \(b.commands)")
        Quality079StoresAcceptanceTests.Place.allowAll(in: a.dir)
        a.sync(at: pt(7)); b.sync(at: pt(8)); a.sync(at: pt(9))
        #expect(!a.commands.contains("fromB") && !b.commands.contains("fromB"),
                "with A's list readable again, B's deleted command is back: A \(a.commands), B \(b.commands)")
    }

    // MARK: Finding 8: a pick equal to a legacy one is the user's own

    /// The migration at launch fails (the folder can't be written); later in the session access returns and the user picks
    /// the same row the legacy file holds. Next launch the migration runs again: both picks are kept (each counts).
    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aPickEqualToALegacyOneIsNotTakenForTheMigration() throws {
        // Fails today: moveIn adds nothing when the picks kept start with those moved in (Learned+MoveIn.swift:13), and
        // the user's own pick is taken for the migration's: one of the two is lost.
        let place = try Quality079StoresAcceptanceTests.Place()
        let url = place.folder.appendingPathComponent("learned.json")
        let x = Quality079StoresAcceptanceTests.pick(77)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isWritableFile(atPath: place.folder.path), "setup: the 555 folder is writable")
        let launch1 = Quality079StoresAcceptanceTests.learnedStore(url)
        #expect(!launch1.moveIn(typosOff: [], picks: [x]), "setup: the failed migration says false")
        Quality079StoresAcceptanceTests.Place.allowAll(in: place.folder)
        launch1.recordPick(x)  // the user's own pick, later in the session
        launch1.flush()
        let launch2 = Quality079StoresAcceptanceTests.learnedStore(url)
        #expect(launch2.moveIn(typosOff: [], picks: [x]), "the second migration")
        let picks = Quality079StoresAcceptanceTests.learnedStore(url).picks
        #expect(picks.filter { $0 == x }.count == 2, "the legacy pick and the user's own: \(picks.filter { $0 == x }.count) kept")
    }

    // MARK: Finding 12: a side copy that wasn't made

    /// A key-value store that drops, silently, every write to a key other than the autocomplete store's own (a side copy
    /// that the system didn't keep).
    final class DroppingKeyValueStore: KeyValueStore, @unchecked Sendable {
        let inner = RecordingKeyValueStore()
        static let kept: Set = [AutocompleteStore.learningKey, AutocompleteStore.metricsKey, AutocompleteStore.switchKey]

        func data(forKey key: String) -> Data? { inner.data(forKey: key) }
        func string(forKey key: String) -> String? { inner.string(forKey: key) }
        func bool(forKey key: String) -> Bool { inner.bool(forKey: key) }
        func set(_ data: Data, forKey key: String) { if Self.kept.contains(key) { inner.set(data, forKey: key) } }
        func set(_ string: String, forKey key: String) { if Self.kept.contains(key) { inner.set(string, forKey: key) } }
        func set(_ bool: Bool, forKey key: String) { if Self.kept.contains(key) { inner.set(bool, forKey: key) } }
        func removeValue(forKey key: String) { inner.removeValue(forKey: key) }
    }

    /// A damaged value whose side copy the store couldn't make: the original is not replaced.
    @Test func theOriginalIsNotReplacedUnlessItsSideCopyIsReallyThere() {
        // Fails today: the side copy is set and taken as made (AutocompleteStore+Kept.swift:28-32, no read back), and the
        // next flush writes over the original (Autocomplete.swift:1007-1008).
        let defaults = DroppingKeyValueStore()
        let damaged = Data(#"{"asked":4012,"shown":1999,"accep"#.utf8)
        defaults.inner.set(damaged, forKey: AutocompleteStore.metricsKey)
        let store = AutocompleteStore(defaults: defaults, writeDelay: 3600)
        store.count { $0.asked += 1 }
        store.flush()
        #expect(defaults.inner.holds(damaged), "the side copy wasn't made, and the original was written over (\(defaults.inner.keys))")
    }
}
