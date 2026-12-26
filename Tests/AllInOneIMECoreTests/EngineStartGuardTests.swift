import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private final class FakeMac: Sendable {
    let kept = Locked<Data?>(initialState: nil)
    let clock = Locked(initialState: Date(timeIntervalSince1970: 1_800_000_000))

    func launch() -> EngineStartGuard {
        EngineStartGuard(load: { self.kept.withLock { $0 } }, save: { data in self.kept.withLock { $0 = data } },
                         now: { self.clock.withLock { $0 } })
    }

    func crashAtStart(_ identity: String = "1.0") -> EngineStartGuard.Start {
        launch().begin(identity: identity)
    }

    func wait(_ seconds: TimeInterval) {
        clock.withLock { $0 += seconds }
    }
}

struct EngineStartGuardTests {
    @Test func twoCrashesInARowRebuildAndAThirdSkipsTheEngine() {
        let mac = FakeMac()
        #expect(mac.crashAtStart() == .normal)
        #expect(mac.crashAtStart() == .normal)
        #expect(mac.crashAtStart() == .rebuilding)
        #expect(mac.crashAtStart() == .skipped)
        #expect(mac.crashAtStart() == .skipped)
    }

    @Test func aStartThatWorkedForgetsTheCrashesBeforeIt() {
        let mac = FakeMac()
        _ = (mac.crashAtStart(), mac.crashAtStart())
        let rebuilt = mac.launch()
        #expect(rebuilt.begin(identity: "1.0") == .rebuilding)
        rebuilt.worked()
        #expect(mac.kept.withLock { $0 } == nil)
        #expect(mac.crashAtStart() == .normal)
    }

    @Test func quittingSoonAfterLaunchIsNoCrash() {
        let mac = FakeMac()
        for _ in 0..<10 {
            let launched = mac.launch()
            #expect(launched.begin(identity: "1.0") == .normal)
            launched.endedOnPurpose()
        }
    }

    @Test func quittingKeepsTheCrashesBeforeIt() {
        let mac = FakeMac()
        _ = (mac.crashAtStart(), mac.crashAtStart())
        let quit = mac.launch()
        #expect(quit.begin(identity: "1.0") == .rebuilding)
        quit.endedOnPurpose()
        #expect(mac.crashAtStart() == .rebuilding)
        #expect(mac.crashAtStart() == .skipped)
    }

    @Test func startingAgainBeforeTheFirstStartWorkedIsNoCrash() {
        let mac = FakeMac()
        let launched = mac.launch()
        for _ in 0..<4 { #expect(launched.begin(identity: "1.0") == .normal) }
        launched.endedOnPurpose()
        #expect(mac.kept.withLock { $0 } == nil)
        let crashed = mac.launch()
        for _ in 0..<4 { _ = crashed.begin(identity: "1.0") }
        #expect(mac.crashAtStart() == .normal)
        #expect(mac.crashAtStart() == .rebuilding)
    }

    @Test func quittingWhileSkippedStaysSkipped() {
        let mac = FakeMac()
        for _ in 0..<3 { _ = mac.crashAtStart() }
        let skipping = mac.launch()
        #expect(skipping.begin(identity: "1.0") == .skipped)
        skipping.endedOnPurpose()
        skipping.worked()
        #expect(mac.crashAtStart() == .skipped)
    }

    @Test func anUpdatedAppOrPackIsTriedAnew() {
        let mac = FakeMac()
        for _ in 0..<4 { _ = mac.crashAtStart("1.0") }
        #expect(mac.crashAtStart("1.1") == .normal)
    }

    @Test func aSkippedEngineIsTriedOnceADay() {
        let mac = FakeMac()
        for _ in 0..<3 { _ = mac.crashAtStart() }
        mac.wait(EngineStartGuard.skippedFor - 1)
        #expect(mac.crashAtStart() == .skipped)
        mac.wait(1)
        #expect(mac.crashAtStart() == .rebuilding)
        #expect(mac.crashAtStart() == .skipped)
    }

    @Test func aClockSetBackDoesntKeepTheEngineOff() {
        let mac = FakeMac()
        for _ in 0..<3 { _ = mac.crashAtStart() }
        mac.wait(-3600)
        #expect(mac.crashAtStart() == .rebuilding)
    }

    @Test func givingUpIsKnownWithoutStartingWhateverTheVersion() {
        let mac = FakeMac()
        #expect(!mac.launch().hasGivenUp)
        for _ in 0..<2 { _ = mac.crashAtStart() }
        #expect(!mac.launch().hasGivenUp)
        _ = mac.crashAtStart()
        #expect(mac.launch().hasGivenUp)
        let retried = mac.launch()
        _ = retried.begin(identity: "1.0", askedByUser: true)
        retried.worked()
        #expect(!mac.launch().hasGivenUp)
    }

    @Test func aDamagedRecordIsIgnored() {
        let mac = FakeMac()
        mac.kept.withLock { $0 = Data("{".utf8) }
        #expect(mac.crashAtStart() == .normal)
        mac.kept.withLock { $0 = Data(#"{"identity":"1.0","unfinishedStarts":9223372036854775807,"lastStart":0}"#.utf8) }
        #expect(mac.crashAtStart() == .rebuilding)
        mac.kept.withLock { $0 = Data(#"{"identity":"1.0","unfinishedStarts":-9223372036854775808,"lastStart":0}"#.utf8) }
        #expect(mac.crashAtStart() == .normal)
    }

    @Test func aRetryTheUserAsksForRebuildsAtOnceAndKeepsTheEngineOnOnceItWorked() {
        let mac = FakeMac()
        for _ in 0..<3 { _ = mac.crashAtStart() }
        let retried = mac.launch()
        #expect(retried.begin(identity: "1.0") == .skipped)
        #expect(retried.begin(identity: "1.0", askedByUser: true) == .rebuilding)
        retried.worked()
        #expect(mac.crashAtStart() == .normal)
    }

    @Test func startingAgainDuringARetryDoesntTurnTheEngineOff() {
        let mac = FakeMac()
        for _ in 0..<3 { _ = mac.crashAtStart() }
        let retried = mac.launch()
        #expect(retried.begin(identity: "1.0", askedByUser: true) == .rebuilding)
        #expect(retried.begin(identity: "1.0") == .rebuilding)
        #expect(mac.crashAtStart() == .skipped)
    }

    @Test func aRetryThatCrashesIsSkippedAtTheNextLaunch() {
        let mac = FakeMac()
        for _ in 0..<3 { _ = mac.crashAtStart() }
        #expect(mac.launch().begin(identity: "1.0", askedByUser: true) == .rebuilding)
        #expect(mac.crashAtStart() == .skipped)
    }
}
