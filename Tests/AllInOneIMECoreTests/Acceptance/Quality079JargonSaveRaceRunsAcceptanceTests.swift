import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Plan row 8's measure: 100 raced runs, 0 local edits replaced (see Quality079JargonSaveRaceAcceptanceTests for the
/// race and the rule). Each run is its own pair of Macs; a seeded generator picks the list both start from, B's change
/// (1-2 lines added, maybe one removed), the user's save on A during A's run (1-2 lines added, maybe one removed), where
/// in the window it lands (before or after the run's config write) and how the editor saves (in place, or renamed
/// over). After the run and three more rounds: every line the user added is on A, every line they removed is gone, and
/// the Macs agree. B's change counted too (its added lines in, its removal applied). Fails today: every raced run loses
/// the user's save to B's list.
@Suite(.serialized)
struct Quality079JargonSaveRaceRunsAcceptanceTests {
    /// A small deterministic generator (the same 100 runs every time).
    struct Seeded {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    @Test func aHundredRacedRunsReplaceNoLocalEdit() throws {
        var random = Seeded(state: 0x5EED_0079)
        var replaced: [String] = []
        var incomingLost: [String] = []
        var apart: [String] = []
        for run in 0..<100 {
            let pool = (0..<8).map { "w\($0)-term：meaning \($0)" }
            var base = Array(pool.prefix(3 + random.next(4)))
            for _ in 0..<random.next(3) { base.swapAt(random.next(base.count), random.next(base.count)) }
            var incoming = base
            let bRemoved = random.next(2) == 0 ? incoming.remove(at: random.next(incoming.count)) : nil
            let bAdded = (0...random.next(2)).map { "b\(run)-\($0)：from B" }
            for line in bAdded { incoming.insert(line, at: random.next(incoming.count + 1)) }
            var saved = base
            let aRemoved = random.next(2) == 0 ? saved.remove(at: random.next(saved.count)) : nil
            let aAdded = (0...random.next(2)).map { "a\(run)-\($0)：saved on A" }
            for line in aAdded { saved.insert(line, at: random.next(saved.count + 1)) }
            let first = random.next(2) == 0, atomic = random.next(2) == 0
            let text = { (lines: [String]) in lines.joined(separator: "\n") + "\n" }

            let race = try JargonRace(base: text(base), incoming: text(incoming))
            let window = RaceWindow()
            race.a.syncRacing(at: pt(6), first: first, window: window) { race.a.save(text(saved), at: pt(6), atomic: atomic) }
            try #require(window.opened == 1, "setup, run \(run): no window")
            let afterRun = race.a.jargonLines
            race.rounds()
            let lines = race.a.jargonLines
            let label = "run \(run) (save \(first ? "before" : "after") the config write, \(atomic ? "renamed over" : "in place"))"
            if !Set(aAdded).isSubset(of: afterRun) || !Set(aAdded).isSubset(of: lines) || aRemoved.map(lines.contains) == true {
                replaced.append("\(label): \(race.a.jargonText.debugDescription)")
            }
            if !Set(bAdded).isSubset(of: lines) || bRemoved.map(lines.contains) == true {
                incomingLost.append("\(label): \(race.a.jargonText.debugDescription)")
            }
            if race.a.jargonBytes != race.b.jargonBytes { apart.append(label) }
        }
        #expect(replaced.isEmpty, "\(replaced.count) of 100 raced runs replaced the user's save; first: \(replaced.prefix(3))")
        #expect(incomingLost.isEmpty, "\(incomingLost.count) of 100 lost B's change; first: \(incomingLost.prefix(3))")
        #expect(apart.isEmpty, "\(apart.count) of 100 ended with the Macs apart; first: \(apart.prefix(3))")
    }
}
