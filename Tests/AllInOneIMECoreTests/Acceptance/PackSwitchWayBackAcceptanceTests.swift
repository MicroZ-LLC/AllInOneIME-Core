import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: the way back failed the last time", .serialized)
struct PackSwitchWayBackAcceptanceTests {
    typealias Rig = PackSwitchRig

    private func rigWhoseWayBackFailed() async throws -> (rig: Rig, bad: Rig.Offer) {
        let rig = try Rig(), bad = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        try await rig.run()
        #expect(rig.look == "live 1.1.0, spare 1.0.0, refused 1.1.0", "the control, only the spare types")
        rig.shell.startAgain()
        rig.shell.types(only: "1.0.0")
        return (rig, bad)
    }

    enum Attempt: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case aSilentUpdate, aSilentUpdateWithinSixHours, aSilentUpdateWithUpdatesOff, aClick

        var testDescription: String { rawValue }
        var looksFurther: Bool { self == .aSilentUpdate || self == .aClick }
        var outcome: LanguagePackAutoUpdate.Outcome? {
            switch self {
            case .aSilentUpdate: return .upToDate
            case .aSilentUpdateWithinSixHours: return .waiting
            case .aSilentUpdateWithUpdatesOff: return .off
            case .aClick: return nil
            }
        }

        func make(in rig: Rig) async throws -> LanguagePackAutoUpdate.Outcome? {
            guard self != .aClick else { return (try? await rig.click()).map { .installed($0) } }
            var config = Config.fresh
            config.checkForUpdates = self != .aSilentUpdateWithUpdatesOff
            return try await rig.run(hours: self == .aSilentUpdateWithinSixHours ? 1 : 7, config: config)
        }
    }

    @Test(arguments: Attempt.allCases)
    func thePackThatTypedIsPutBackAndLoadedBeforeAnythingElseIsLookedAt(_ attempt: Attempt) async throws {
        let (rig, _) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        #expect(try await attempt.make(in: rig) == attempt.outcome)
        #expect(Array(rig.shell.diary.prefix(3)) == ["swap", "reload 1.0.0"] + (attempt.looksFurther ? ["index"] : []), "\(rig.shell.diary)")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
        #expect(rig.names == [rig.recordName, "zh-pinyin"], "\(rig.names)")
    }

    @Test(arguments: Attempt.allCases)
    func aWayBackThatFailsAgainEndsTheAttemptAndChangesNothing(_ attempt: Attempt) async throws {
        let (rig, bad) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        try rig.offer(bad, rig.publish("1.2.0"))
        let before = rig.everything
        for nth in 1...9 { rig.shell.on(.swap, nth) { throw CocoaError(.fileWriteUnknown) } }
        #expect(try await attempt.make(in: rig) == (attempt == .aClick ? nil : .failed))
        #expect(rig.shell.diary == ["swap"] && rig.changes(since: before) == [], "\(rig.shell.diary), \(rig.look)")
        #expect(rig.store.settle(rig.pack), "the next start tries it again")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
    }

    @Test(arguments: Attempt.allCases, [true, false])
    func aVersionRefusedBeforeAnotherOneGivesWayAsWell(_ attempt: Attempt, theOtherIsRefusedToo: Bool) async throws {
        let (rig, _) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        try rig.keep(target: "1.2.0", refused: theOtherIsRefusedToo ? true : nil, refusedBefore: ["1.0.5", "1.1.0"], hoursAgo: 0)
        #expect(try await attempt.make(in: rig) == attempt.outcome)
        #expect(Array(rig.shell.diary.prefix(2)) == ["swap", "reload 1.0.0"], "\(rig.shell.diary)")
        #expect(rig.holds(rig.old) && rig.names == [rig.recordName, "zh-pinyin"], "\(rig.look), \(rig.names)")
    }

    @Test(arguments: Rig.Caller.allCases)
    func aCancelDuringTheWayBackStillLoadsThePackThatIsBack(caller: Rig.Caller) async throws {
        let (rig, _) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        let isCancelled = Locked<[Bool]>(initialState: [])
        var app = rig.shell.app()
        let reload = app.reload
        app.reload = {
            isCancelled.withLock { $0.append(Task.isCancelled) }
            await reload()
        }
        let updated = try await rig.stopped(at: .swap, 1) { [app] in try await rig.update(by: caller, hours: 7, app: app) }
        #expect(!updated && rig.shell.diary.starts(with: ["swap", "reload 1.0.0"]), "\(rig.shell.diary)")
        #expect(isCancelled.withLock { $0 } == [false], "the app isn't asked in a cancelled task")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
    }

    enum Next: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case aHigherVersionDoesNotTypeEither, aHigherVersionCannotBeSwappedIn, aHigherVersionCannotBeDownloaded
        case thereIsNoRoomForAHigherVersion, theBadVersionIsWithdrawn, theIndexCannotBeRead

        var testDescription: String { rawValue }
    }

    @Test(arguments: Next.allCases, Rig.Caller.allCases)
    func whateverComesNextThePackThatTypedIsLiveAgain(next: Next, caller: Rig.Caller) async throws {
        let (rig, bad) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        let higher = try rig.publish("1.2.0")
        try rig.offer(next == .theBadVersionIsWithdrawn ? [Rig.Offer(version: "1.0.0")] : [bad, higher])
        switch next {
        case .aHigherVersionCannotBeSwappedIn: rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        case .aHigherVersionCannotBeDownloaded: rig.breakArchive(of: higher)
        case .thereIsNoRoomForAHigherVersion: rig.shell.free { 0 }
        case .theIndexCannotBeRead: rig.breakIndex()
        case .aHigherVersionDoesNotTypeEither, .theBadVersionIsWithdrawn: break
        }
        #expect(try await rig.update(by: caller, hours: 7) == false)
        #expect(rig.holds(rig.old) && !rig.hasSpare, "\(rig.look) after \(rig.shell.diary)")
        rig.store.settle(rig.pack)
        #expect(rig.holds(rig.old), "after the next start: \(rig.look)")
    }

    @Test(arguments: Rig.Caller.allCases)
    func aHigherVersionThatDoesNotTypeEitherIsRefusedAndSoIsTheOneBeforeIt(caller: Rig.Caller) async throws {
        let (rig, bad) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        let higher = try rig.publish("1.2.0")
        try rig.offer(bad, higher)
        #expect(try await rig.update(by: caller, hours: 7) == false)
        #expect(rig.look == "live 1.0.0, refused 1.2.0")
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 14) == .upToDate, "1.2.0 isn't tried again by itself")
        try rig.offer(bad)
        #expect(try await rig.run(hours: 21) == .upToDate, "neither is 1.1.0")
        #expect(rig.shell.count(.archive) == 0 && rig.shell.count(.types) == 0 && rig.holds(rig.old), "\(rig.look), \(rig.shell.diary)")
    }

    @Test(arguments: Rig.Caller.allCases)
    func aHigherVersionThatTypesStaysAndNothingElseIsLeft(caller: Rig.Caller) async throws {
        let (rig, bad) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        let higher = try rig.publish("1.2.0")
        try rig.offer(bad, higher)
        rig.shell.types(only: "1.0.0", "1.2.0")
        #expect(try await rig.update(by: caller, hours: 7))
        #expect(rig.look == "live 1.2.0" && rig.holds(higher.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        #expect(!rig.store.settle(rig.pack))
    }

    @Test(arguments: Rig.Caller.allCases, [true, false])
    func aKillAtAnyStepOfTheNextSwitchKeepsThePackThatTyped(caller: Rig.Caller, itTypes: Bool) async throws {
        let (rig, bad) = try await rigWhoseWayBackFailed()
        defer { rig.cleanUp() }
        try rig.offer(bad, rig.publish("1.2.0"))
        if itTypes { rig.shell.types(only: "1.0.0", "1.2.0") }
        let copies = rig.copies()
        try await rig.update(by: caller, hours: 7)
        rig.shell.watch(nil)
        let killed = copies.withLock { $0 }
        #expect(killed.contains { $0.step == "types 1.2.0" }, "the control: \(killed.map(\.step))")
        for (step, store) in killed {
            store.settle(rig.pack)
            #expect(rig.holds(rig.old, in: store), "killed at \(step): \(Rig.look(rig.pack, in: store))")
        }
    }
}
