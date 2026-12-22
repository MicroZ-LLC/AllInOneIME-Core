import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct JoinRig {
    static let own = "C's own version"

    let p: SyncedPair
    let c: ProbeMac
    let what: String
    let joinsAt: Double
    let behind: Double
    let records: Set<String>
    var list: SyncedListKey { p.list }
    var macs: [ProbeMac] { [p.a, p.b, c] }

    init(_ list: SyncedListKey, age: Double, behind: Double, _ name: String, _ change: (inout Config) -> Void = { _ in }) throws {
        p = SyncedPair(list, "first-\(name)")
        self.behind = behind
        what = "\(list.key), removed \(Int(age)) min before C's first sync, C's clock \(Int(behind)) min behind, \(name)"
        joinsAt = 11 + age
        try #require(p.ready, "setup \(what): \(p.report)")
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10.2))
        p.b.sync(at: pt(10.4))
        try #require(p.neither(list.gone), "setup \(what): \(p.report)")
        records = Set((SyncDriveText.removals(list.key, in: p.drive) ?? [:]).keys)
        c = p.third("first-\(name)-C") { config in
            list.add(&config, list.gone)
            EditableItem.command.set(&config, list.gone, Self.own)
            change(&config)
        }
    }

    @discardableResult
    func sync(_ index: Int, at minute: Double) -> ICloudSyncEngine.Report {
        macs[index].sync(at: pt(joinsAt + minute - (index == 2 ? behind : 0)))
    }

    func rounds(_ order: [Int], from minute: Double, count: Int = 2) {
        for round in 0..<count { for (step, index) in order.enumerated() { sync(index, at: minute + Double(round) * 3 + Double(step)) } }
    }

    func expectKept(_ order: [Int], _ when: String) {
        let whole = "\(what), order \(order), \(when)"
        expectProbe(p.all(macs, have: list.gone), "\(whole): C's \(list.gone) is on every Mac (\(p.report(macs)))")
        if list.key == ICloudSync.commandsKey {
            let versions = macs.map { EditableItem.command.read($0.config, list.gone) }
            expectProbe(versions.allSatisfy { $0 == Self.own }, "\(whole): C's version of it (\(versions))")
        }
        expectProbe([list.start[0], list.start[2]].allSatisfy { p.all(macs, have: $0) }, "\(whole): nothing else lost (\(p.report(macs)))")
        let left = records.intersection((SyncDriveText.removals(list.key, in: p.drive) ?? [:]).keys)
        expectProbe(left.isEmpty, "\(whole): the removal record is gone (\(left))")
    }

    func expectQuiet(at minute: Double) {
        let lists = macs.map { list.items($0.config) }
        expectProbe(lists.allSatisfy { $0 == lists[0] }, "\(what): the same list everywhere (\(lists))")
        let uploads = macs.indices.map { sync($0, at: minute + Double($0)).uploaded }
        expectProbe(uploads.allSatisfy(\.isEmpty), "\(what): one more run of each uploads nothing (\(uploads))")
    }
}

@Suite
struct SyncFirstSyncAfterRemovalAcceptanceTests {
    private static let lists = SyncedListKey.all.filter(\.mergedOnJoin)
    private static let orders = OverlapOrder.all.filter { !$0.overwriting }

    @Test(arguments: SyncCases.some(lists, orders, [1, 60 * 1440], [0, 60], 10))
    func aFirstSyncKeepsAnItemThatAnotherMacRemovedBefore(
        _ given: (list: SyncedListKey, order: OverlapOrder, age: Double, behind: Double)
    ) throws {
        let (list, order, age, behind) = given
        let rig = try JoinRig(list, age: age, behind: behind, "keep")
        rig.sync(2, at: 0)
        expectProbe(list.items(rig.c.config).contains(list.gone), "\(rig.what): C holds it after its first sync (\(rig.p.report(rig.macs)))")
        rig.rounds(order.macs, from: 1)
        rig.expectKept(order.macs, "two rounds")
        rig.rounds(order.macs, from: 10)
        rig.expectKept(order.macs, "four rounds")
        rig.expectQuiet(at: 20)
    }

    @Test(arguments: SyncCases.some(lists, orders, [0, 60]))
    func aRemovalMadeAfterTheFirstSyncHoldsOnTheJoinedMacToo(_ given: (list: SyncedListKey, order: OverlapOrder, behind: Double)) throws {
        let (list, order, behind) = given
        let rig = try JoinRig(list, age: 1, behind: behind, "removed later")
        rig.sync(2, at: 0)
        rig.rounds([0, 1], from: 1, count: 1)
        try #require(list.items(rig.p.a.config).contains(list.gone), "setup \(rig.what): \(rig.p.report(rig.macs))")
        rig.p.a.edit(at: pt(rig.joinsAt + 5)) { list.remove(&$0, list.gone) }
        rig.sync(0, at: 5.2)
        rig.rounds(order.macs, from: 6)
        expectProbe(rig.p.none(rig.macs, have: list.gone), "\(rig.what), order \(order.macs): gone everywhere (\(rig.p.report(rig.macs)))")
        rig.expectQuiet(at: 20)
    }

    @Test(arguments: EditableItem.all)
    func anItemThatICloudAlsoHasIsStillTakenFromICloudAtTheFirstSync(_ item: EditableItem) throws {
        let list = item.list
        let rig = try JoinRig(list, age: 1, behind: 0, "both have it") { config in
            list.add(&config, item.name)
            item.set(&config, item.name, item.theirs)
        }
        let inICloud = try #require(item.read(rig.p.a.config, item.name))
        try #require(item.read(rig.c.config, item.name) == item.theirs, "setup \(rig.what)")
        let report = rig.sync(2, at: 0)
        rig.rounds([0, 1, 2], from: 1)
        let versions = rig.macs.map { item.read($0.config, item.name) }
        expectProbe(versions.allSatisfy { $0 == inICloud }, "\(rig.what): iCloud's version everywhere (\(versions))")
        if list.key == ICloudSync.commandsKey {
            expectProbe(report.replacedCommands == [item.name], "\(rig.what): only it is reported as replaced (\(report.replacedCommands))")
        }
        rig.expectQuiet(at: 20)
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, [false, true]))
    func aMacThatSyncedBeforeAndWasOffHonoursARemovalMadeMeanwhile(_ list: SyncedListKey, _ alsoAdds: Bool) throws {
        let p = SyncedPair(list, "first-off")
        let c = p.third("first-off-C")
        SyncDriveText.rounds([c, p.a, p.b], from: 7, count: 1)
        try #require(p.ready && list.items(c.config).contains(list.gone), "setup: \(p.report([p.a, p.b, c]))")
        SyncListMergeRound2RejoinAcceptanceTests.sync(false, c, at: pt(11))
        if alsoAdds { c.edit(at: pt(12)) { list.add(&$0, list.x) } }
        p.a.edit(at: pt(13)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(13.2))
        SyncListMergeRound2RejoinAcceptanceTests.sync(true, c, at: pt(20))
        let macs = [c, p.a, p.b]
        SyncDriveText.rounds(macs, from: 21, count: 2)
        expectProbe(p.none(macs, have: list.gone), "\(list.key): the removal holds (\(p.report(macs)))")
        if alsoAdds { expectProbe(p.all(macs, have: list.x), "\(list.key): what C added stays (\(p.report(macs)))") }
        SyncDriveText.expectQuietAndEqual(list, macs, at: 40, "\(list.key), back after being off")
    }

    @Test(arguments: SyncCases.some(lists, [false, true]))
    func aRemovalHoldsBetweenTwoMacsThatJoinedWithTheSameItems(_ list: SyncedListKey, _ secondRemoves: Bool) throws {
        let w = ProbeWorld()
        let drive = w.drive("first-same")
        let macs = ["A", "B"].map { name in
            ProbeMac("first-same-\(name)", in: w, drive: drive) { config in
                list.prepare(&config)
                for item in list.start where !list.items(config).contains(item) { list.add(&config, item) }
            }
        }
        SyncDriveText.rounds(macs, from: 1, count: 1)
        let (remover, other) = secondRemoves ? (macs[1], macs[0]) : (macs[0], macs[1])
        remover.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        SyncDriveText.rounds([remover, other], from: 11, count: 2)
        for mac in macs {
            expectProbe(Set(list.items(mac.config)) == Set(list.start).subtracting([list.gone]),
                        "\(list.key), removed on \(remover.name): \(mac.name) holds \(list.items(mac.config))")
        }
        SyncDriveText.expectQuietAndEqual(list, macs, at: 30, "\(list.key), joined with the same items")
    }

    @Test(arguments: SyncCases.some(lists, 2))
    func aFirstSyncThatHadToWaitForICloudKeepsTheItemToo(_ list: SyncedListKey) throws {
        let rig = try JoinRig(list, age: 1, behind: 0, "no iCloud at first")
        rig.c.use(drive: rig.p.world.root.appendingPathComponent("nowhere/drive"))
        for run in 0..<2 { rig.sync(2, at: Double(run)) }
        rig.c.use(drive: rig.p.drive)
        rig.rounds([2, 0, 1], from: 3)
        rig.expectKept([2, 0, 1], "iCloud came back")
        rig.expectQuiet(at: 20)
    }

    @Test func aFirstSyncRefusedForAnInvalidCommandKeepsTheItemOnceThatIsRepaired() throws {
        let rig = try JoinRig(.commands, age: 1, behind: 0, "refused first") { $0.customCommands.append(probeCommand("bad1")) }
        for run in 0..<2 {
            let report = rig.sync(2, at: Double(run))
            expectProbe(report.refused[ICloudSync.commandsKey] != nil, "\(rig.what), run \(run + 1): refused (\(report.refused))")
        }
        rig.c.edit(at: pt(rig.joinsAt + 3)) { $0.customCommands.removeAll { $0.name == "bad1" } }
        rig.sync(2, at: 4)
        rig.rounds([0, 1, 2], from: 5)
        rig.expectKept([0, 1, 2], "repaired")
        rig.expectQuiet(at: 20)
    }
}
