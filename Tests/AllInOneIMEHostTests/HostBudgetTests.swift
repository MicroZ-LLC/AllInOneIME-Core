import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct HostBudgetTests {
    static let keyLimits: [HostCall: Int] = [.substring: 2, .total: 6]
    static let timerLimits: [HostCall: Int] = [.substring: 9, .total: 15]
    static let slow: [HostCall: TimeInterval] = [.substring: 0.5, .length: 0.05, .selectedRange: 0.05, .markedRange: 0.05]
    static let slowKey: TimeInterval = 1.0

    static func turns(on profile: HostProfile, answers: HostAnswers = HostAnswers(),
                      stressSeeds: Int = 30) -> (turns: [HostTurnCalls], failures: [HostFailure]) {
        var scenarios = HostScenarioFiles.all().compactMap { try? HostScenarioFiles.read($0) }.filter { $0.profiles.contains(profile) }
        for seed in UInt64(1)...UInt64(stressSeeds) {
            let (header, steps) = HostStress.scenario(seed: seed)
            if let scenario = try? HostCaseParser.parse(HostStress.text(header, steps), fallbackName: "stress") { scenarios.append(scenario) }
        }
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            var all: (turns: [HostTurnCalls], failures: [HostFailure]) = ([], [])
            for scenario in scenarios {
                let run = HostRun(scenario, profile: profile)
                run.field.answers = answers
                all.failures += run.run().map { HostFailure(line: $0.line, message: "\(scenario.name): \($0.message)") }
                all.turns += run.everyTurn
            }
            return all
        }
    }

    static func over(_ turns: [HostTurnCalls]) -> [String] {
        turns.compactMap { turn in
            let limits = turn.what == "timer" ? timerLimits : keyLimits
            let over = limits.filter { turn.calls[$0.key] > $0.value }
            return over.isEmpty ? nil : "\(turn.what) (line \(turn.line)): \(turn.calls)"
        }
    }

    @Test(arguments: HostProfile.allCases)
    func everyKeyStaysWithinItsCalls(_ profile: HostProfile) {
        let over = Self.over(Self.turns(on: profile).turns)
        #expect(over.isEmpty, "\(over.count) over \(Self.keyLimits) / \(Self.timerLimits): \(over.prefix(5))")
    }

    @Test(arguments: HostProfile.allCases)
    func aSlowHostDoesntHoldUpAKey(_ profile: HostProfile) {
        let turns = Self.turns(on: profile, answers: HostAnswers(latency: Self.slow)).turns.filter { $0.what != "timer" }
        let slow = turns.filter { $0.spent > Self.slowKey }.map { "\($0.what) (line \($0.line)): \($0.spent) s, \($0.calls)" }
        #expect(slow.isEmpty, "\(slow.count) keys over \(Self.slowKey) s: \(slow.prefix(5))")
        #expect(!turns.contains { $0.calls[.substring] > 2 })
    }

    @Test(arguments: HostProfile.allCases)
    func garbageAnswersNeitherCrashNorMultiplyTheCalls(_ profile: HostProfile) {
        let (turns, failures) = Self.turns(on: profile, answers: HostAnswers(garbageEvery: 3, random: HostStress.SplitMix(seed: 76)))
        let over = Self.over(turns)
        #expect(over.isEmpty, "\(over.count) over the limits: \(over.prefix(5))")
        let broken = failures.filter { $0.message.contains("past the text's end") || $0.message.contains("still composed") }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
        #expect(turns.count > 1000)
    }

    @Test func theLimitsCatchAKeyReadingTheWholeText() {
        let reading = HostTurnCalls(line: 1, what: ".", calls: {
            var calls = HostCallCount()
            for _ in 0..<8 { calls.add(.substring) }
            for _ in 0..<5 { calls.add(.selectedRange) }
            return calls
        }(), spent: 0)
        #expect(Self.over([reading]).count == 1)
    }
}
