import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079QuestionsSetAsideMoveFailsAcceptanceTests {
    typealias Place = Quality079StoresAcceptanceTests.Place

    static let on = ICloudSyncSettings(enabled: true, recentQuestions: true)
    static let cutOff = Data("{ \"entries\": [ cut off".utf8)

    @Test(.enabled(if: Quality079Permissions.hold, "this process writes a 555 folder (root): the case can't be made"))
    func aSetAsideWhoseMoveFailsIsNotASyncedRun() throws {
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
