import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsUnreadableAcceptanceTests {
    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)

    static func others(in folder: URL, except: String) -> [String] {
        Quality079StoresAcceptanceTests.Place.allowAll(in: folder)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0 != except }.sorted()
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aSyncRunLeavesAnUnreadableQuestionsFileWhereItIsAndUsesItOnceReadable() throws {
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
        a.ask("Quokka only on A", at: pt(6))
        let url = a.engine.questionsURL
        let mine = try Data(contentsOf: url)
        let icloud = drive.appendingPathComponent("AllInOneIME").appendingPathComponent(ICloudSync.questionsFile)
        let up = try Data(contentsOf: icloud)
        let cleared = a.state.questionsCleared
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

        let next = a.sync(at: pt(8))
        b.sync(at: pt(9))
        #expect(next.outcome == .synced, "the next run, with the file readable: \(next.outcome)")
        #expect(Set(a.questions) == ["Quokka from A", "Quokka from B", "Quokka only on A"], "A: \(a.questions)")
        #expect(Set(b.questions) == ["Quokka from A", "Quokka from B", "Quokka only on A"], "B: \(b.questions)")
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aQuestionAskedWhileTheFileIsUnreadableIsNotWrittenOverIt() throws {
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
        #expect(QuestionHistory.load(from: url).entries.map(\.question).contains("Quokka earlier"))
    }

    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func removingOneQuestionWhileTheFileIsUnreadableDoesNotDeleteTheFile() throws {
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
