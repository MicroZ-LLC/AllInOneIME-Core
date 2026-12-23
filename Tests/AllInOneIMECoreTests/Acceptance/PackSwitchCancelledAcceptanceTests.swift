import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: the update is cancelled", .serialized)
struct PackSwitchCancelledAcceptanceTests {
    typealias Caller = PackSwitchRig.Caller

    struct Stop: Sendable, CustomTestStringConvertible {
        let call: PackSwitchCall, nth: Int
        var testDescription: String { "at \(call.rawValue) \(nth)" }

        init(_ call: PackSwitchCall, _ nth: Int = 1) { (self.call, self.nth) = (call, nth) }
    }

    static let ofTheSilentUpdateBeforeTheSwap = [Stop(.index), Stop(.quiet), Stop(.archive), Stop(.unpacked), Stop(.quiet, 2), Stop(.types)]
    static let ofAClickBeforeTheSwap = [Stop(.index), Stop(.archive), Stop(.unpacked), Stop(.types)]
    static let fromTheSwapOn = [Stop(.swap), Stop(.swapped), Stop(.reload), Stop(.types, 2)]
    static let onTheWayBack = [Stop(.swap, 2), Stop(.swapped, 2), Stop(.reload, 2)]

    @Test(arguments: ofTheSilentUpdateBeforeTheSwap)
    func beforeTheSwapASilentUpdateLeavesNothingAndCountsNothing(_ stop: Stop) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        try rig.keep(target: "1.1.0", failures: 2)
        let before = rig.everything
        let isIn = try await rig.stopped(at: stop.call, stop.nth) { try await rig.update(by: .silentUpdate) }
        #expect(!isIn && rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [])
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 0.1) == .installed(rig.installed(new)), "it isn't held back for six hours")
    }

    @Test(arguments: ofAClickBeforeTheSwap)
    func beforeTheSwapAClickLeavesEvenTheRefusalAsItWas(_ stop: Stop) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try await rig.refuse("1.1.0")
        let before = rig.everything
        await #expect(throws: (any Error).self) { try await rig.stopped(at: stop.call, stop.nth) { try await rig.click() } }
        #expect(rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [])
    }

    @Test(arguments: Caller.allCases, fromTheSwapOn)
    func fromTheSwapOnAGoodTrialIsBroughtToItsEnd(caller: Caller, stop: Stop) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        let isIn = try await rig.stopped(at: stop.call, stop.nth) { try await rig.update(by: caller) }
        #expect(isIn && rig.shell.diary.suffix(4) == ["types 1.0.0", "swap", "reload 1.1.0", "types 1.1.0"], "\(rig.shell.diary)")
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test(arguments: Caller.allCases, fromTheSwapOn + onTheWayBack)
    func fromTheSwapOnABadTrialGoesBackAllTheWay(caller: Caller, stop: Stop) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        let isIn = try await rig.stopped(at: stop.call, stop.nth) { try await rig.update(by: caller) }
        #expect(!isIn && rig.shell.diary.suffix(3) == ["types 1.1.0", "swap", "reload 1.0.0"], "\(rig.shell.diary)")
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.holds(rig.old))
        #expect(rig.names == [rig.recordName, "zh-pinyin"], "\(rig.names)")
    }

    @Test(arguments: [true, false])
    func afterTheSwapTheAppIsNotAskedInACancelledTask(makesATrial: Bool) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let cancelled = Locked<[Bool]>(initialState: [])
        var app = rig.shell.app(trial: makesATrial)
        let (reload, types) = (app.reload, app.types)
        app.reload = {
            cancelled.withLock { $0.append(Task.isCancelled) }
            await reload()
        }
        if let types {
            app.types = {
                cancelled.withLock { $0.append(Task.isCancelled) }
                return await types()
            }
        }
        let isIn = try await rig.stopped(at: .swapped, 1) { [app] in try await rig.update(by: .silentUpdate, app: app) }
        #expect(isIn && cancelled.withLock { $0 } == (makesATrial ? [false, false, false] : [false]),
                "an app that sleeps between two looks would say at once that nothing types")
    }

    @Test func withoutATrialACancelBeforeThePackIsPutInPlaceLeavesNothing() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let before = rig.everything
        let isIn = try await rig.stopped(at: .quiet, 2) { try await rig.update(by: .silentUpdate, app: rig.shell.app(trial: false)) }
        #expect(!isIn && rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [])
    }
}
