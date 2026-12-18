import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

/// No key waits for the character before a run of characters typed straight in (Core PR #19, round 2: the lead's binding
/// decision on the PR's independent review, finding 1, 2026-12-17: "NO new read on a key's path"; the read is made after
/// the run's first key was answered, off its path, and no key waits for it). The acceptance tests, written by an author
/// other than the implementation's (AGENTS.md rule 11). What the keys ask of the field: WebViewApps079RunStartRead…
/// in the core's tests.
///
/// The rig is the host scenarios' (`HostRun`): the session in a field of each profile's host, what it wants of the field
/// read through the host's text-input API (`FieldReader`), each call counted, on a host as slow as a busy one
/// (`HostBudgetTests.slow`: each substring half a second, each other call 50 ms, the run's own clock: nothing sleeps).
///
/// Measured on origin/release-0.7.9 (2026-12-17): on every profile, no key below makes a single call of the host, so
/// none waits (0 s); at 08db4e3 the first key of each run makes two (where the caret is, and the character before it:
/// 0.55 s). Typed: English, "100" there, then "0" (a run's first key after text already there), "hello", Return, "ab",
/// ←, "c", Tab, "d", ⌫ ⌫, "e"; Chinese (digits and spaces straight in), "1", 你好 picked with Space, "2", Return, a space,
/// "3". What the read after a key costs is the shell's, off the key's path: none of these keys' time.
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

    /// Each key's calls of the host and the time they took, the scenario `source` typed on `profile` as slow as
    /// `HostBudgetTests.slow` says; and what failed.
    static func keys(_ source: String, on profile: HostProfile) throws -> (keys: [HostTurnCalls], failures: [HostFailure]) {
        let scenario = try HostCaseParser.parse(source, fallbackName: "run-start")
        return UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            let run = HostRun(scenario, profile: profile)
            run.field.answers = HostAnswers(latency: HostBudgetTests.slow)
            let failures = run.run()
            return (run.everyTurn.filter { $0.what != "timer" && !$0.what.hasPrefix("modifiers") }, failures)
        }
    }

    /// On every profile, as slow as a busy host: every key of the runs above, each run's first included, makes no call
    /// of the host and waits 0 s, as before the pull request (08db4e3: the first key of each run, 0.55 s).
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
