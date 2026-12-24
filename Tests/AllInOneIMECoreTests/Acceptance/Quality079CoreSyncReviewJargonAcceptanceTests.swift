import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSyncReviewJargonAcceptanceTests {
    @Test func aListDeletedDuringAJoinTakesICloudsListInTheSameRun() throws {
        let world = ProbeWorld()
        let drive = world.drive("review-d-join")
        let b = ProbeMac("review-d-B", in: world, drive: drive) { $0.iCloudSync = JargonRace.sync }
        b.jargon("from-B\n", at: pt(0))
        b.edit(at: pt(0)) { $0.redaction.customWords = ["Quokkacorp"] }
        b.sync(at: pt(1))
        let a = ProbeMac("review-d-A", in: world, drive: drive) { $0.iCloudSync = JargonRace.sync }
        a.jargon("mine-on-A\n", at: pt(0))
        let window = RaceWindow()
        let run = a.syncRacing(at: pt(2), window: window) { try? FileManager.default.removeItem(at: a.jargonURL) }
        try #require(window.opened == 1, "setup: no window")
        expectProbe(!isFailure(run.outcome), "the run did not fail (\(run.outcome))")
        expectProbe(a.jargonBytes == Data("from-B\n".utf8), "iCloud's list written in the same run (\(a.jargonText.debugDescription))")
        expectProbe(!run.uploaded.contains(ICloudSync.jargonKey), "nothing of the older read went up (\(run.uploaded))")
        let settings = (try? String(contentsOf: drive.appendingPathComponent("AllInOneIME/settings.json"), encoding: .utf8)) ?? ""
        expectProbe(!settings.contains("mine-on-A"), "settings.json has no line of the deleted list")
    }

    @Test func aListDeletedDuringANormalRunTakesICloudsListInTheSameRun() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        let window = RaceWindow()
        let run = race.a.syncRacing(at: pt(6), window: window) { try? FileManager.default.removeItem(at: race.a.jargonURL) }
        try #require(window.opened == 1, "setup: no window")
        expectProbe(!isFailure(run.outcome), "the run did not fail (\(run.outcome))")
        expectProbe(race.a.jargonBytes == Data("alpha\nbeta\ngamma-from-B\n".utf8), "iCloud's list written in the same run (\(race.a.jargonText.debugDescription))")
        expectProbe(!run.uploaded.contains(ICloudSync.jargonKey), "nothing went up (\(run.uploaded))")
    }

    @Test func aListDeletedJustBeforeTheReReadTakesICloudsListInTheSameRun() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        var e = race.a.engine
        e.now = { pt(6) }
        let url = race.a.jargonURL
        e.beforeJargonCheck = { attempt in if attempt == 1 { try? FileManager.default.removeItem(at: url) } }
        let run = e.run()
        expectProbe(!isFailure(run.outcome), "the run did not fail (\(run.outcome))")
        expectProbe(race.a.jargonBytes == Data("alpha\nbeta\ngamma-from-B\n".utf8), "iCloud's list written in the same run (\(race.a.jargonText.debugDescription))")
        expectProbe(!run.uploaded.contains(ICloudSync.jargonKey), "nothing went up (\(run.uploaded))")
    }

    private func isFailure(_ outcome: ICloudSyncEngine.Report.Outcome) -> Bool {
        if case .failed = outcome { return true }
        return false
    }
}
