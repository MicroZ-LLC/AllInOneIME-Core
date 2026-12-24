import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct RunStartSlowHostAcceptanceTests {
    static let english = """
        LANG english
        TEXT "100|"
        TYPE "0"
        TYPE "hello"
        KEY enter
        TYPE "ab"
        KEY left
        TYPE "c"
        KEY tab
        TYPE "d"
        KEY backspace backspace
        TYPE "e"
        """
    static let chinese = """
        LANG chinese
        TEXT "|"
        TYPE "1"
        TYPE "nihao "
        TYPE "2"
        KEY enter
        TYPE " "
        TYPE "3"
        """

    static func keys(_ source: String, on profile: HostProfile) throws -> (keys: [HostTurnCalls], failures: [HostFailure]) {
        let scenario = try HostCaseParser.parse(source, fallbackName: "run-start")
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            let run = HostRun(scenario, profile: profile)
            run.field.answers = HostAnswers(latency: HostBudgetTests.slow)
            let failures = run.run()
            return (run.everyTurn.filter { $0.what != "timer" && !$0.what.hasPrefix("modifiers") }, failures)
        }
    }

    @Test(arguments: HostProfile.allCases)
    func noKeyWaitsForTheCharacterBeforeItsRun(_ profile: HostProfile) throws {
        for (name, source, count) in [("English", Self.english, 16), ("Chinese", Self.chinese, 11)] {
            let (keys, failures) = try Self.keys(source, on: profile)
            #expect(failures.isEmpty, "\(profile), \(name): \(failures.prefix(3))")
            #expect(keys.count == count, "the premise, \(profile), \(name): \(keys.map(\.what))")
            let waited = keys.filter { $0.calls[.total] > 0 || $0.spent > 0 }
            #expect(waited.isEmpty, "\(profile), \(name): \(waited.map { "\($0.what) (line \($0.line)): \($0.calls), \($0.spent) s" })")
        }
    }
}
