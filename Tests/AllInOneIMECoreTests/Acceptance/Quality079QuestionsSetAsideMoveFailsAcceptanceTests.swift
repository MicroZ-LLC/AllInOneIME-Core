import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// The independent review of PR #18 at fbcd7ad, finding "A failed quarantine move still counts as synced"
/// (ICloudSyncEngine+Questions.swift:107), written by a separate agent (AGENTS.md rules 11 and 20): the implementer never
/// edits this file; if a test looks wrong, say so in the PR.
///
/// A sync run that finds this Mac's questions file readable but not a questions file sets it aside
/// (`setAsideQuestions`). The move is made with `try?`: when it fails (the file's folder can't be written: a read-only
/// or full disk, permissions), the error is dropped, the run forgets the questions its record has seen
/// (`State.questionsSeen`) and returns `.skipped`, which the run reports as synced. The bad file stays where it was, the
/// questions are not merged, and nothing says so.
///
/// What must happen, as the review puts it: a move that fails is no set-aside. The run says so (it fails with the move's
/// error, or waits for the questions) and leaves the record of the questions seen as it was; it forgets them only once the
/// file was moved. The app's layout: the questions file in the data folder, the sync's record in a folder of its own in it
/// (`ICloudSync.State.defaultURL`: "iCloudSync/state.json"), so a data folder that can't be written still lets the record
/// be written. Through the sync review's rig (`ProbeWorld`, `ProbeMac`); temporary folders only, every permission given
/// back before they go.
@Suite(.serialized)
struct Quality079QuestionsSetAsideMoveFailsAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let cutOff = Data("{ \"entries\": [ cut off".utf8)

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aSetAsideWhoseMoveFailsIsNotASyncedRun() throws {
        // Fails today: setAsideQuestions (ICloudSyncEngine+Questions.swift:106-114) drops the move's error (`try?`), then
        // clears `questionsSeen` and returns `.skipped`, which `run` (ICloudSyncEngine.swift:371) leaves as synced.
        let world = ProbeWorld()
        let a = ProbeMac("q079-r18-move", in: world, drive: world.drive("q079-r18-move")) { $0.iCloudSync = Self.on }
        let data = a.dir.appendingPathComponent("AllInOneIME", isDirectory: true)
        try FileManager.default.createDirectory(at: data.appendingPathComponent("iCloudSync"), withIntermediateDirectories: true)
        defer { Place.allowAll(in: data) }
        a.engine.questionsURL = data.appendingPathComponent("recent-questions.json")
        a.engine.stateURL = data.appendingPathComponent("iCloudSync/state.json")
        a.ask("Quokka from A", at: pt(1))
        let first = a.sync(at: pt(2))
        let seen = a.state.questionsSeen
        try #require(first.outcome == .synced && !seen.isEmpty, "the premise: A synced its question (\(first.outcome), \(seen.count) seen)")
        let url = a.engine.questionsURL
        try Self.cutOff.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: data.path)
        try #require(!FileManager.default.isWritableFile(atPath: data.path), "setup: the 555 folder is writable")
        try #require(FileManager.default.isReadableFile(atPath: url.path), "setup: the questions file can't be read")

        let report = a.sync(at: pt(3))
        Place.allowAll(in: data)
        try #require((try? Data(contentsOf: url)) == Self.cutOff && report.questionsSetAside == nil,
                     "the premise: the move failed, the bad file is where it was (set aside: \(report.questionsSetAside ?? "nothing"))")
        let says: Bool
        switch report.outcome {
        case .failed: says = true
        case .waiting: says = report.waitingFor.contains(.recentQuestions)
        default: says = false
        }
        #expect(says, "the run says \(report.outcome) (waiting for \(report.waitingFor)), though this Mac's questions file was neither set aside nor merged")
        #expect(a.state.questionsSeen == seen,
                "the questions A's record has seen were forgotten, though nothing was set aside: \(a.state.questionsSeen.count) of \(seen.count)")
        withExtendedLifetime(world) {}
    }
}
