import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079Round4AcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)
    typealias Hook = Quality079Round2SyncAcceptanceTests.Hook

    static func twoMacs(_ world: ProbeWorld, _ name: String) -> (a: ProbeMac, b: ProbeMac, drive: URL) {
        let drive = world.drive(name)
        let a = ProbeMac("q079-r4A", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-r4B", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        return (a, b, drive)
    }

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

    static func clear(_ mac: ProbeMac) throws {
        try QuestionHistory.update(at: mac.engine.questionsURL) { $0 = QuestionHistory() }
    }

    @Test func aClearDuringARunSurvivesAQuitBeforeItsRecordIsMade() throws {
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-quit")
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        a.ask("Private on A", at: pt(6))
        let cleared: Set = ["Shared one", "Asked on B", "Private on A"]
        _ = try Self.run(a, at: pt(7)) { try Self.clear(a) }
        a.sync(at: pt(8)); b.sync(at: pt(9)); a.sync(at: pt(10))
        #expect(Set(a.questions).isDisjoint(with: cleared), "after relaunch A has \(a.questions) back")
        #expect(Set(b.questions).isDisjoint(with: cleared), "the Clear didn't reach B: \(b.questions)")
    }

    @Test func aClearThatInterruptedARunKeepsAQuestionDatedByAFastClockCleared() throws {
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-skew")
        b.ask("From B's fast clock", at: pt(20))
        b.sync(at: pt(20)); a.sync(at: pt(2)); b.sync(at: pt(21))
        #expect(a.questions == ["From B's fast clock"], "setup")
        a.ask("Private on A", at: pt(3))
        _ = try Self.run(a, at: pt(4)) { try Self.clear(a) }
        a.engine.recordQuestionsClear(at: pt(4))
        a.sync(at: pt(5)); b.sync(at: pt(22)); a.sync(at: pt(6))
        #expect(!a.questions.contains("From B's fast clock") && !a.questions.contains("Private on A"), "A: \(a.questions)")
        #expect(!b.questions.contains("From B's fast clock"), "B: \(b.questions)")
    }

    enum TokenFailure: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case noneBefore
        case earlierOne
        var testDescription: String { rawValue }
    }

    @Test func whenTheFirstDeletionCannotBeRecordedARunGoingOnCommitsNoQuestions() throws {
        try Self.checkTokenFailure(.noneBefore)
    }

    @Test(.enabled(if: Self.hasImmutableFlag, "no immutable file flag on this platform: the case can't be made"))
    func whenALaterDeletionCannotBeRecordedARunGoingOnCommitsNoQuestions() throws {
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

    @Test func aRunThatFirstLooksAtAHalfDoneClearBringsNothingBack() throws {
        let world = ProbeWorld()
        let (a, b, _) = Self.twoMacs(world, "quality079-r4-half")
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(5))
        let url = a.engine.questionsURL
        try Data(UUID().uuidString.utf8).write(to: QuestionHistory.deletionsURL(of: url))
        _ = try Self.run(a, at: pt(6)) { try FileManager.default.removeItem(at: url) }
        #expect(a.questions.isEmpty, "a run that saw the Clear half done wrote the questions back: \(a.questions)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aCommandDeletedOnTheOtherMacStaysDeletedWhateverTheJargonListsState() throws {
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

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aPickEqualToALegacyOneIsNotTakenForTheMigration() throws {
        let place = try Quality079StoresAcceptanceTests.Place()
        let url = place.folder.appendingPathComponent("learned.json")
        let x = Quality079StoresAcceptanceTests.pick(77)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: place.folder.path)
        try #require(!FileManager.default.isWritableFile(atPath: place.folder.path), "setup: the 555 folder is writable")
        let launch1 = Quality079StoresAcceptanceTests.learnedStore(url)
        #expect(!launch1.moveIn(typosOff: [], picks: [x]), "setup: the failed migration says false")
        Quality079StoresAcceptanceTests.Place.allowAll(in: place.folder)
        launch1.recordPick(x)
        launch1.flush()
        let launch2 = Quality079StoresAcceptanceTests.learnedStore(url)
        #expect(launch2.moveIn(typosOff: [], picks: [x]), "the second migration")
        let picks = Quality079StoresAcceptanceTests.learnedStore(url).picks
        #expect(picks.filter { $0 == x }.count == 2, "the legacy pick and the user's own: \(picks.filter { $0 == x }.count) kept")
    }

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

    @Test func theOriginalIsNotReplacedUnlessItsSideCopyIsReallyThere() {
        let defaults = DroppingKeyValueStore()
        let damaged = Data(#"{"asked":4012,"shown":1999,"accep"#.utf8)
        defaults.inner.set(damaged, forKey: AutocompleteStore.metricsKey)
        let store = AutocompleteStore(defaults: defaults, writeDelay: 3600)
        store.count { $0.asked += 1 }
        store.flush()
        #expect(defaults.inner.holds(damaged), "the side copy wasn't made, and the original was written over (\(defaults.inner.keys))")
    }
}
