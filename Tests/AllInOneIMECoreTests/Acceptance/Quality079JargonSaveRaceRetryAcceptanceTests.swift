import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Plan row 8, case (4): the run's re-check and its bounded retry (see Quality079JargonSaveRaceAcceptanceTests). These
/// need a seam the engine doesn't have yet, so this file compiles only once it exists:
///
///     /// Called on the run's thread just before each check that this Mac's jargon file is still the one the run read,
///     /// ahead of replacing it: attempt 1, then each retry after a mismatch. The tests' seam to save the file at that
///     /// point. Nothing in the app.
///     public var beforeJargonCheck: (_ attempt: Int) -> Void = { _ in }
///
/// (the same shape as `beforeQuestionsCommit`). Only the existing seam, the config write, is in the window before the
/// first check; a save on every retry needs one inside the retry loop.
@Suite(.serialized)
struct Quality079JargonSaveRaceRetryAcceptanceTests {
    final class Saves: @unchecked Sendable {
        var attempts: [Int] = []
        var last: Data?
    }

    /// One save just before the first check, none after: the run sees the mismatch, merges again from the file as it is
    /// now, and writes that in the same run (B's line in, the saved line kept).
    @Test func aSaveBeforeTheCheckIsMergedInTheSameRun() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        let saves = Saves()
        var e = race.a.engine
        e.now = { pt(6) }
        e.beforeJargonCheck = { attempt in
            saves.attempts.append(attempt)
            if attempt == 1 { race.a.save("alpha\nbeta\ndelta-from-A\n", at: pt(6)) }
        }
        let report = e.run()
        #expect(saves.attempts.count >= 2, "the run checked the file \(saves.attempts.count) time(s): no retry after the save")
        #expect(race.a.jargonLines == ["alpha", "beta", "gamma-from-B", "delta-from-A"],
                "the retry's merge (\(report.outcome)): \(race.a.jargonText.debugDescription)")
        race.rounds()
        #expect(race.b.jargonLines == ["alpha", "beta", "gamma-from-B", "delta-from-A"], "B: \(race.b.jargonText.debugDescription)")
        #expect(race.a.jargonBytes == race.b.jargonBytes, "the Macs don't agree")
    }

    /// A writer that saves before every check: the run gives up after its bound (at most 10 checks) and replaces
    /// nothing; the file holds the writer's last save. The next run, the writer stopped, converges with every saved line.
    @Test func aWriterThatKeepsSavingMakesTheRunGiveUpWithoutReplacingAnything() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        let saves = Saves()
        var e = race.a.engine
        e.now = { pt(6) }
        e.beforeJargonCheck = { attempt in
            saves.attempts.append(attempt)
            guard saves.attempts.count <= 50 else { return }  // a run that never gives up still ends this test
            let text = "alpha\nbeta\n" + (1...saves.attempts.count).map { "delta-\($0)\n" }.joined()
            race.a.save(text, at: pt(6))
            saves.last = Data(text.utf8)
        }
        let report = e.run()
        #expect((2...10).contains(saves.attempts.count), "the run checked the file \(saves.attempts.count) time(s)")
        #expect(race.a.jargonBytes == saves.last && !report.jargonChanged,
                "the run replaced the writer's save (\(report.outcome)): \(race.a.jargonText.debugDescription)")
        let saved = ProbeMac.lines(saves.last)
        let next = race.a.sync(at: pt(6.5))
        #expect(race.a.jargonLines.isSuperset(of: saved), "the next run (\(next.outcome)): \(race.a.jargonText.debugDescription)")
        race.rounds()
        #expect(race.a.jargonLines.isSuperset(of: saved) && race.b.jargonLines.isSuperset(of: saved),
                "after three rounds: A \(race.a.jargonText.debugDescription), B \(race.b.jargonText.debugDescription)")
        #expect(race.a.jargonBytes == race.b.jargonBytes, "the Macs don't agree")
    }
}
