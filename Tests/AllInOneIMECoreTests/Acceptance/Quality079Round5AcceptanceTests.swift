import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, rows 2 and 9, round 5: reproductions of the fourth outside review (row2/review4-agy.md),
/// findings 1 to 4. What the user does during a run is put at the engine's seam `beforeQuestionsCommit`, on the run's own
/// thread: nothing waits, the test holds no lock. Through the sync review's rig (`ProbeWorld`, `ProbeMac`).
@Suite(.serialized)
struct Quality079Round5AcceptanceTests {
    static let questionsOn = ICloudSyncSettings(enabled: true, recentQuestions: true)
    typealias R4 = Quality079Round4AcceptanceTests

    /// A and B synced: A asked "Shared one", B asked "Asked on B" and "B again" since, so A's next run has a merge to
    /// write. B's questions as B has them.
    /// `settings`: the settings category synced too (it carries "Remember recent questions" to the other Mac).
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

    // MARK: Finding 1: a file damaged during a run

    /// This Mac's questions file is damaged (cut off) between the run's read and its commit. That never becomes a Clear:
    /// the other Mac keeps its questions, and this Mac gets them back.
    @Test func aQuestionsFileDamagedDuringARunNeverBecomesAClear() throws {
        // Fails today: `refused` (ICloudSyncEngine+Questions.swift:171) decodes the damaged bytes as no questions, so every
        // question the run had is "gone" and recorded as a Clear dated by the newest (:179-180); a later run uploads it.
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

    // MARK: Finding 2: Remember turned off in the app's order, during a run

    /// The Mac app turns Remember off in this order: the mark of a deletion without a Clear, then the file deleted (on
    /// its file queue, later), then the switch saved. A run reads the file after the mark and before the deletion. That
    /// is never a Clear: after Remember is on again, the other Mac still has its questions. (The settings aren't synced,
    /// so the switch stays on B.)
    @Test func rememberTurnedOffInTheAppsOrderDuringARunIsNeverAClear() throws {
        // Fails today: the run takes the mark away as it reads (ICloudSyncEngine+Questions.swift:52-57); at its commit
        // the file is gone with Remember still on in the config, and `refused` records a Clear (:163-180).
        let world = ProbeWorld()
        let (a, b, bHad) = Self.setup(world, "quality079-r5-off-order", settings: false)
        a.engine.forgetQuestionsSeen()  // the mark, at once
        _ = try R4.run(a, at: pt(6)) { try R4.clear(a) }  // the file deleted, on the file queue
        a.edit(at: pt(6.5)) { $0.rememberQuestions = false }  // the switch saved
        a.sync(at: pt(7)); b.sync(at: pt(8))
        a.edit(at: pt(9)) { $0.rememberQuestions = true }
        a.sync(at: pt(9)); b.sync(at: pt(10)); a.sync(at: pt(11)); b.sync(at: pt(12))
        #expect(Set(b.questions).isSuperset(of: bHad), "Remember turned off on A cleared B's questions: \(b.questions)")
    }

    /// The same for a file set aside when a question was saved over it unreadable (`QuestionHistory.write`: the mark of a
    /// set-aside first, then the file moved, then the new question written): the run reads the file after the mark and
    /// before the move. A file set aside is never a Clear.
    @Test func aFileSetAsideDuringARunIsNeverAClear() throws {
        // Fails today: as above, with the set-aside mark (`marks`, ICloudSyncEngine+Questions.swift:187).
        let world = ProbeWorld()
        let (a, b, bHad) = Self.setup(world, "quality079-r5-set-aside", settings: false)
        let url = a.engine.questionsURL
        // The save's first step, as `QuestionHistory.setAsideIfUnreadable` makes it: the mark.
        try Data(ICloudSync.dateText(pt(6)).utf8).write(to: QuestionHistory.setAsideMark(of: url))
        _ = try R4.run(a, at: pt(6)) {
            // Its next steps: the file moved aside, the new question written.
            let aside = url.deletingLastPathComponent().appendingPathComponent("recent-questions (unreadable 2027-01-01 000000).json")
            try FileManager.default.moveItem(at: url, to: aside)
            try QuestionHistory.update(at: url) { $0.record(.init(question: "Asked on A", answer: "an answer", date: pt(6.2))) }
        }
        a.sync(at: pt(7)); b.sync(at: pt(8)); a.sync(at: pt(9)); b.sync(at: pt(10))
        #expect(Set(b.questions).isSuperset(of: bHad), "a file set aside on A cleared B's questions: \(b.questions)")
    }

    // MARK: Finding 3: a Clear during a Mac's first sync

    /// B synced a question; A, syncing the questions for the first time (no record yet), writes the merge here and is about
    /// to upload when the user clears. With the app's queued record of the Clear made after the run, or the app quit
    /// before it: no run brings the cleared questions back, and the Clear reaches B.
    @Test(arguments: [true, false])
    func aClearDuringTheFirstSyncSurvives(recordMade: Bool) throws {
        // Fails today without the record: `refused` keeps nothing as seen and infers no Clear where there is no record
        // yet (ICloudSyncEngine+Questions.swift:163-166), so the next run merges B's question back. The code before the
        // branch, with the Clear just after that first run, inferred it from the questions seen.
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

    // MARK: Finding 4: commands added on both Macs while jargon sync was off

    /// A joins while iCloud's jargon.txt isn't downloaded yet (a placeholder: the list waits, the commands join). The user
    /// turns jargon sync off on A; each Mac adds a command; A turns it on again. Both commands are kept on both Macs.
    @Test func commandsAddedOnBothMacsWhileJargonSyncWasOffAreBothKept() throws {
        // Fails today: the commands of a category whose list waited are planned in normal mode once it is on again
        // (`planJoinedCommands`, ICloudSyncEngine+Jargon.swift:29-41; the category was never joined, so never paused):
        // the newer whole list wins and the older addition is lost. The code before the branch joined them again (a merge).
        let world = ProbeWorld()
        let drive = world.drive("quality079-r5-commands")
        let b = ProbeMac("q079-r5B", in: world, drive: drive) { $0.customCommands = [probeCommand("shared")] }
        b.jargon("from-B\n", at: pt(0))
        b.sync(at: pt(1))
        // iCloud's jargon.txt not downloaded on A yet: a placeholder.
        let folder = drive.appendingPathComponent("AllInOneIME")
        let list = folder.appendingPathComponent("jargon.txt"), placeholder = folder.appendingPathComponent(".jargon.txt.icloud")
        let bytes = try Data(contentsOf: list)
        try FileManager.default.moveItem(at: list, to: placeholder)
        let a = ProbeMac("q079-r5A", in: world, drive: drive)
        let joined = a.sync(at: pt(2))
        #expect(a.commands == ["shared"] && joined.waitingFor.contains(.jargon), "setup: \(a.commands), \(joined.waitingFor)")
        a.edit(at: pt(3)) { $0.iCloudSync.jargon = false }
        a.sync(at: pt(3))
        try FileManager.default.removeItem(at: placeholder)  // downloaded meanwhile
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
