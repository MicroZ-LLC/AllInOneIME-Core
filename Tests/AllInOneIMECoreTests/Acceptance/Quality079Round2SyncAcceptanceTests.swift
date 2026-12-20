import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079Round2SyncAcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)

    final class Hook: @unchecked Sendable {
        var called = false
        var problem: Error?
    }

    static func run(_ engine: ICloudSyncEngine, before commit: ICloudSyncEngine.QuestionsCommit,
                    during: @escaping () throws -> Void) throws -> (report: ICloudSyncEngine.Report, called: Bool) {
        var engine = engine
        let hook = Hook()
        engine.beforeQuestionsCommit = { kind in
            guard kind == commit, !hook.called else { return }
            hook.called = true
            do { try during() } catch { hook.problem = error }
        }
        let report = engine.run()
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        return (report, hook.called)
    }

    enum Order: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case saveFirst, deleteFirst
        var testDescription: String { rawValue }
    }

    static func turnRememberOff(_ mac: ProbeMac, at date: Date, order: Order = .saveFirst) throws {
        func save() { mac.edit(at: date) { $0.rememberQuestions = false } }
        if order == .saveFirst { save() }
        mac.engine.forgetQuestionsSeen()
        try QuestionHistory.update(at: mac.engine.questionsURL) { $0 = QuestionHistory() }
        if order == .deleteFirst { save() }
    }

    @Test(arguments: Order.allCases)
    func rememberTurnedOffBeforeTheRunReadsTheQuestionsLeavesNoneInTheFile(_ order: Order) throws {
        let world = ProbeWorld()
        let drive = world.drive("quality079-r2-off-before")
        let a = ProbeMac("q079-r2A", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        let b = ProbeMac("q079-r2B", in: world, drive: drive) { $0.iCloudSync = Self.questionsOn }
        a.ask("Secret one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.edit(at: pt(4)) { $0.maxTokens = 3333 }
        b.sync(at: pt(5))
        try Self.checkOffBeforeRead(a, at: pt(6), order: order)
    }

    @Test(arguments: Order.allCases)
    func rememberTurnedOffBeforeTheFirstSyncReadsTheQuestionsLeavesNoneInTheFile(_ order: Order) throws {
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
            $0.customCommands = [probeCommand("beta")]
        }
        a.ask("Secret one", at: pt(3))
        try Self.checkOffBeforeRead(a, at: pt(4), order: order)
    }

    static func checkOffBeforeRead(_ a: ProbeMac, at date: Date, order: Order) throws {
        var engine = a.engine
        engine.now = { date }
        let hook = Hook()
        engine.writeConfig = { config, old, keys, url in
            if !hook.called {
                hook.called = true
                do { try Self.turnRememberOff(a, at: date, order: order) } catch { hook.problem = error }
            }
            return try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
        }
        let report = engine.run()
        try #require(hook.called, "setup: the run wrote no config (\(report.outcome))")
        try #require(hook.problem == nil, "setup: \(String(describing: hook.problem))")
        #expect(!a.config.rememberQuestions, "setup: Remember is off")
        #expect(a.questions.isEmpty, "Remember turned off during the run, but the file has \(a.questions) (\(report.outcome))")
    }

    @Test func aClearDuringARunThenTheSameQuestionAskedAgainBringsNothingBack() throws {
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
        let (report, called) = try Self.run(engine, before: .local) {
            _ = try QuestionHistory().write(to: url)
            var again = QuestionHistory()
            again.record(.init(question: "Same question", answer: "the answer after the Clear", date: pt(6.5)))
            _ = try again.write(to: url)
        }
        try #require(called, "setup: the run made no merge to write (\(report.outcome))")
        let left = QuestionHistory.load(from: url).entries
        #expect(left.map(\.question) == ["Same question"] && left.first?.answer == "the answer after the Clear",
                "after the Clear the file has \(left.map { "\($0.question) (\($0.answer))" }) (\(report.outcome))")
        a.engine.recordQuestionsClear(at: pt(6.2))
        a.sync(at: pt(7)); b.sync(at: pt(8)); a.sync(at: pt(9))
        #expect(a.questions == ["Same question"] && QuestionHistory.load(from: url).entries.first?.answer == "the answer after the Clear",
                "A after the next runs: \(a.questions)")
        #expect(b.questions == ["Same question"], "B after the next runs: \(b.questions)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func anUnreadableJargonListStopsNoCustomCommandFromArriving() throws {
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

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 folder (root): the case can't be made"))
    func aJargonListWhoseFolderCannotBeListedIsNotReplacedOnceAccessReturns() throws {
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
            $0.customCommands = [probeCommand("beta")]
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: words.path)
        try #require(!FileManager.default.isReadableFile(atPath: url.path), "setup: the list is readable")
        var engine = a.engine
        engine.now = { pt(2) }
        let hook = Hook()
        engine.writeConfig = { config, old, keys, configURL in
            hook.called = true
            Quality079StoresAcceptanceTests.Place.allowAll(in: words)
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
