import Foundation
import Testing
@testable import AllInOneIMECore

extension PackSwitchTogetherAcceptanceTests {
    @Test(arguments: [true, false])
    func aWayBackThatFailedInAClickIsMadeByTheReadySilentUpdateBeforeItsTrial(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.2.0"), bad = try rig.publish("1.1.0"), diary = Locked<[String]>(initialState: [])
        rig.shell.types(only: ["1.0.0"] + (itTypes ? ["1.2.0"] : []))
        other.types(only: "1.0.0")
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        let app = try app(rig, duringQuiet: 2, itWaited: false) {
            try rig.offer(bad)
            await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click(app: other.app()) }
            #expect(rig.look == "live 1.1.0, spare 1.0.0, refused 1.1.0", "the control")
            diary.withLock { $0 = rig.shell.diary }
        }
        #expect(try await rig.run(app: app) == (itTypes ? .installed(rig.installed(new)) : .failed))
        #expect(Array(rig.shell.diary.dropFirst(diary.withLock { $0.count })) == Self.wayBackThenTrial(typing: itTypes))
        #expect(rig.look == (itTypes ? "live 1.2.0" : "live 1.0.0, refused 1.2.0") && rig.holds(itTypes ? new.files : rig.old))
    }

    @Test(arguments: [true, false])
    func aWayBackThatFailedInTheSilentUpdateIsMadeByTheReadyClickBeforeItsTrial(itTypes: Bool) async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let new = try rig.publish("1.2.0"), click = Locked<Click?>(initialState: nil)
        rig.shell.types(only: "1.0.0")
        other.types(only: ["1.0.0"] + (itTypes ? ["1.2.0"] : []))
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        let app = try app(rig, whileItAsks: Self.withTheOldPack) {
            try rig.offer(new)
            let started = await clickUntilItIsUnpacked(rig, other)
            click.withLock { $0 = started }
        }
        #expect(try await rig.run(app: app) == .failed)
        let clicked = await click.withLock { $0 }?.result
        #expect((try? clicked?.get()) == (itTypes ? rig.installed(new) : nil))
        #expect(other.diary == Self.wayBackThenTrial(typing: itTypes).filter { $0 != "swap" })
        #expect(rig.look == (itTypes ? "live 1.2.0" : "live 1.0.0, refused 1.2.0") && rig.holds(itTypes ? new.files : rig.old))
    }

    private static func wayBackThenTrial(typing itTypes: Bool) -> [String] {
        ["swap", "reload 1.0.0", "types 1.0.0", "swap", "reload 1.2.0", "types 1.2.0"] + (itTypes ? [] : ["swap", "reload 1.0.0"])
    }

    private func failsTheWayBackTwice(_ rig: PackSwitchRig) -> Locked<[String: String]> {
        let before = Locked<[String: String]>(initialState: [:])
        rig.shell.on(.swap, 2) { throw CocoaError(.fileWriteUnknown) }
        rig.shell.on(.swap, 3) {
            before.withLock { $0 = rig.everything }
            throw CocoaError(.fileWriteUnknown)
        }
        return before
    }

    private func isAsBefore(_ rig: PackSwitchRig, _ before: Locked<[String: String]>) {
        #expect(rig.shell.count(.swap) == 3, "the control, the way back was tried again: \(rig.shell.diary)")
        #expect(rig.changes(since: before.withLock { $0 }).filter { !$0.contains(".tmp-") } == [], "\(rig.look)")
        #expect(rig.look == "live 1.1.0, spare 1.0.0, refused 1.1.0")
        #expect(rig.store.settle(rig.pack) && rig.holds(rig.old), "the next start has the pack that typed")
    }

    @Test func aWayBackThatFailsAgainInTheTurnOfTheReadyClickEndsItAndChangesNothing() async throws {
        let (rig, other) = try rigAndOther()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let new = try rig.publish("1.2.0"), click = Locked<Click?>(initialState: nil), before = failsTheWayBackTwice(rig)
        rig.shell.types(only: "1.0.0", "1.2.0")
        let app = try app(rig, whileItAsks: Self.withTheOldPack) {
            try rig.offer(new)
            let started = await clickUntilItIsUnpacked(rig, other)
            click.withLock { $0 = started }
        }
        #expect(try await rig.run(app: app) == .failed)
        let clicked = await click.withLock { $0 }?.result
        #expect(throws: (any Error).self) { try clicked?.get() }
        #expect(other.diary == [], "nothing is loaded and nothing is tried")
        isAsBefore(rig, before)
    }
}
