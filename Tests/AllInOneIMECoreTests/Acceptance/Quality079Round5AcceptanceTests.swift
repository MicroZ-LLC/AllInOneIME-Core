import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079Round5AcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)
    typealias R4 = Quality079Round4AcceptanceTests

    static func setup(_ world: ProbeWorld, _ name: String, settings: Bool = true) -> (a: ProbeMac, b: ProbeMac, bHad: Set<String>) {
        let drive = world.drive(name)
        let sync = ICloudSyncSettings(enabled: true, settings: settings, recentQuestions: true)
        let a = ProbeMac("q079-r5A", in: world, drive: drive) { $0.iCloudSync = sync }
        let b = ProbeMac("q079-r5B", in: world, drive: drive) { $0.iCloudSync = sync }
        a.ask("Shared one", at: pt(1))
        a.sync(at: pt(2)); b.sync(at: pt(3))
        b.ask("Asked on B", at: pt(4))
        b.sync(at: pt(4.5)); a.sync(at: pt(4.6))
        b.ask("B again", at: pt(5))
        b.sync(at: pt(5.5))
        return (a, b, Set(b.questions))
    }

    @Test func aQuestionsFileDamagedDuringARunNeverBecomesAClear() throws {
        let world = ProbeWorld()
        let (a, b, bHad) = Self.setup(world, "quality079-r5-damaged")
        let url = a.engine.questionsURL
        _ = try R4.run(a, at: pt(6)) {
            let bytes = try Data(contentsOf: url)
            try bytes.prefix(bytes.count / 2).write(to: url)
        }
        a.sync(at: pt(7)); b.sync(at: pt(8)); a.sync(at: pt(9)); b.sync(at: pt(10)); a.sync(at: pt(11))
        #expect(Set(b.questions).isSuperset(of: bHad), "a file damaged on A cleared B's questions: \(b.questions)")
        #expect(Set(a.questions).isSuperset(of: bHad), "A didn't get the questions back: \(a.questions)")
    }

    @Test func rememberTurnedOffInTheAppsOrderDuringARunIsNeverAClear() throws {
        let world = ProbeWorld()
        let (a, b, bHad) = Self.setup(world, "quality079-r5-off-order", settings: false)
        a.engine.forgetQuestionsSeen()
        _ = try R4.run(a, at: pt(6)) { try R4.clear(a) }
        a.edit(at: pt(6.5)) { $0.rememberQuestions = false }
        a.sync(at: pt(7)); b.sync(at: pt(8))
        a.edit(at: pt(9)) { $0.rememberQuestions = true }
        a.sync(at: pt(9)); b.sync(at: pt(10)); a.sync(at: pt(11)); b.sync(at: pt(12))
        #expect(Set(b.questions).isSuperset(of: bHad), "Remember turned off on A cleared B's questions: \(b.questions)")
    }

    @Test func aFileSetAsideDuringARunIsNeverAClear() throws {
        let world = ProbeWorld()
        let (a, b, bHad) = Self.setup(world, "quality079-r5-set-aside", settings: false)
        let url = a.engine.questionsURL
        try Data(ICloudSync.dateText(pt(6)).utf8).write(to: QuestionHistory.setAsideMark(of: url))
        _ = try R4.run(a, at: pt(6)) {
            let aside = url.deletingLastPathComponent().appendingPathComponent("recent-questions (unreadable 2027-01-01 000000).json")
            try FileManager.default.moveItem(at: url, to: aside)
            try QuestionHistory.update(at: url) { $0.record(.init(question: "Asked on A", answer: "an answer", date: pt(6.2))) }
        }
        a.sync(at: pt(7)); b.sync(at: pt(8)); a.sync(at: pt(9)); b.sync(at: pt(10))
        #expect(Set(b.questions).isSuperset(of: bHad), "a file set aside on A cleared B's questions: \(b.questions)")
    }

    @Test(arguments: [true, false])
    func aClearDuringTheFirstSyncSurvives(recordMade: Bool) throws {
        let world = ProbeWorld()
        let (a, b, _) = R4.twoMacs(world, "quality079-r5-first-\(recordMade)")
        b.ask("Q1 on B", at: pt(1))
        b.sync(at: pt(2))
        a.ask("Q2 on A", at: pt(3))
        var engine = a.engine
        engine.now = { pt(4) }
        let (report, called) = try Quality079Round2SyncAcceptanceTests.run(engine, before: .upload) { try R4.clear(a) }
        try #require(called, "setup: the first run had nothing to upload (\(report.outcome))")
        if recordMade { a.engine.recordQuestionsClear(at: pt(4)) }
        a.sync(at: pt(5)); b.sync(at: pt(6)); a.sync(at: pt(7))
        let cleared: Set = ["Q1 on B", "Q2 on A"]
        #expect(Set(a.questions).isDisjoint(with: cleared), "A has cleared questions back: \(a.questions)")
        #expect(Set(b.questions).isDisjoint(with: cleared), "the Clear didn't reach B: \(b.questions)")
    }

    @Test func commandsAddedOnBothMacsWhileJargonSyncWasOffAreBothKept() throws {
        let world = ProbeWorld()
        let drive = world.drive("quality079-r5-commands")
        let b = ProbeMac("q079-r5B", in: world, drive: drive) { $0.customCommands = [probeCommand("shared")] }
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        let folder = drive.appendingPathComponent("AllInOneIME")
        let list = folder.appendingPathComponent("jargon.txt"), placeholder = folder.appendingPathComponent(".jargon.txt.icloud")
        let bytes = try Data(contentsOf: list)
        try FileManager.default.moveItem(at: list, to: placeholder)
        let a = ProbeMac("q079-r5A", in: world, drive: drive)
        let joined = a.sync(at: pt(2))
        #expect(a.commands == ["shared"] && joined.waitingFor.contains(.jargon), "setup: \(a.commands), \(joined.waitingFor)")
        a.edit(at: pt(3)) { $0.iCloudSync.jargon = false }
        a.sync(at: pt(3))
        try FileManager.default.removeItem(at: placeholder)
        try bytes.write(to: list)
        b.edit(at: pt(4)) { $0.customCommands.append(probeCommand("fromB")) }
        b.sync(at: pt(4))
        a.edit(at: pt(5)) { $0.customCommands.append(probeCommand("fromA")) }
        a.edit(at: pt(6)) { $0.iCloudSync.jargon = true }
        a.sync(at: pt(6)); b.sync(at: pt(7)); a.sync(at: pt(8))
        #expect(Set(a.commands).isSuperset(of: ["fromA", "fromB"]), "A: \(a.commands)")
        #expect(Set(b.commands).isSuperset(of: ["fromA", "fromB"]), "B: \(b.commands)")
    }
}
