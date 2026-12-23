import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonRandomHistoryAcceptanceTests {
    static let longRun = ProcessInfo.processInfo.environment["ALLINONEIME_JARGON_SEEDS"]
    static let steps = 30

    static let newOnly = [2, 3].flatMap { count in [false, true].map { JargonHistoryPlan(newer: count, older: 0, switches: $0) } }
    static let withOlder = [1, 2].flatMap { count in [false, true].map { JargonHistoryPlan(newer: count, older: 1, switches: $0) } }

    static func batches(_ seeds: String) -> [ClosedRange<Int>] {
        seeds.split(separator: ",").flatMap { part -> [ClosedRange<Int>] in
            let ends = part.split(separator: "-").compactMap { Int($0) }
            guard let first = ends.first, let last = ends.last, first <= last else { return [] }
            return stride(from: first, through: last, by: 2).map { $0...min($0 + 1, last) }
        }
    }

    static func cases(_ plans: [JargonHistoryPlan]) -> [(JargonHistoryPlan, ClosedRange<Int>)] {
        plans.flatMap { plan in
            batches(longRun ?? "1-20").filter { longRun != nil || (($0.lowerBound / 2).isMultiple(of: 2)) != plan.switches }.map { (plan, $0) }
        }
    }

    static func play(_ seed: Int, _ plan: JargonHistoryPlan, steps: Int = Self.steps) throws -> JargonHistoryResult {
        var history = try JargonHistory(seed: seed, plan: plan)
        try #require(history.isReady, "setup: seed \(seed), \(plan)")
        return try history.play(steps)
    }

    private func expectNoLoss(_ plan: JargonHistoryPlan, _ seeds: ClosedRange<Int>) throws {
        var failures: [Int] = [], shortest: (steps: Int, story: String)?, rounds = 0, events = 0
        for seed in seeds {
            let result = try Self.play(seed, plan)
            rounds = max(rounds, result.rounds)
            events = max(events, result.longest)
            guard result.failed else { continue }
            failures.append(seed)
            guard failures.count <= 2 else { continue }
            for steps in 0...Self.steps where steps < shortest?.steps ?? .max {
                let shorter = try Self.play(seed, plan, steps: steps)
                if shorter.failed { shortest = (steps, shorter.story) }
            }
        }
        print("JARGON-HISTORIES \(plan), seeds \(seeds.lowerBound)-\(seeds.upperBound): failed \(failures), steps \(events), rounds \(rounds)")
        #expect(failures.isEmpty, Comment(rawValue: "seeds \(failures) fail, the shortest after \(shortest?.steps ?? 0) steps: \(shortest?.story ?? "")"))
    }

    @Test(arguments: cases(newOnly))
    func noLineIsLostAndTheMacsAgree(_ plan: JargonHistoryPlan, _ seeds: ClosedRange<Int>) throws { try expectNoLoss(plan, seeds) }

    @Test(arguments: cases(withOlder))
    func aMacOn078TakesNoLineAMacOfThisVersionHolds(_ plan: JargonHistoryPlan, _ seeds: ClosedRange<Int>) throws { try expectNoLoss(plan, seeds) }
}
