import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079JargonSaveRaceRetryAcceptanceTests {
    final class Saves: @unchecked Sendable {
        var attempts: [Int] = []
        var last: Data?
    }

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

    @Test func aWriterThatKeepsSavingMakesTheRunGiveUpWithoutReplacingAnything() throws {
        let race = try JargonRace(base: "alpha\nbeta\n", incoming: "alpha\nbeta\ngamma-from-B\n")
        let saves = Saves()
        var e = race.a.engine
        e.now = { pt(6) }
        e.beforeJargonCheck = { attempt in
            saves.attempts.append(attempt)
            guard saves.attempts.count <= 50 else { return }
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
