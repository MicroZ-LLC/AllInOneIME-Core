import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct Reading: Sendable, CustomTestStringConvertible {
    let bFirst: Bool
    let bReadsBefore: Bool

    var testDescription: String { "\(bFirst ? "B" : "A") syncs first, B \(bReadsBefore ? "read" : "missed") A's upload" }

    static let all = [false, true].flatMap { first in [false, true].map { Reading(bFirst: first, bReadsBefore: $0) } }
}

private enum LateArrival: String, CaseIterable, Sendable { case beforeTheRemoval, afterTheRemoval, onceButOverwritten }

@Suite
struct SyncOlderVersionUnreadUploadAcceptanceTests {
    private static let based = SyncedListKey.all.filter { OlderMac.keysWithABase.contains($0.key) }

    private func upload(_ rig: MixedRig, _ reading: Reading, at minute: Double = 19.2, _ change: (inout Config) -> Void) throws {
        rig.p.a.edit(at: pt(minute), change)
        let report = rig.p.a.sync(at: pt(minute + 0.2))
        try #require(report.uploaded.contains(rig.list.key), "setup \(rig.what): A's change is up (\(report.uploaded))")
        if reading.bReadsBefore { rig.p.b.sync(at: pt(minute + 0.4)) }
    }

    private func expectVersion(_ rig: MixedRig, _ item: EditableItem, _ want: String, _ when: String) {
        let versions = rig.configs.map { item.read($0, item.name) }
        expectProbe(versions.allSatisfy { $0 == want }, "\(rig.what), \(when): every Mac holds \(want) (\(versions))")
    }

    @Test(arguments: SyncCases.some(based, LatestEntry.allCases, Reading.all))
    private func anOriginalItemRemovedOn078OverAnUnreadAdditionGoesAwayAndTheAdditionStays(
        _ given: (SyncedListKey, LatestEntry, Reading)
    ) throws {
        let (list, latest, reading) = given
        let rig = try MixedRig(list, latest, "removal over an unread addition, \(reading.testDescription)")
        let added = rig.unheld
        try #require(!added.isEmpty, "setup \(rig.what)")
        let want = Set(rig.held[0]).subtracting([list.gone]).union([added])
        try upload(rig, reading) { list.add(&$0, added) }
        try rig.olderRemoves(list.gone, at: 20)
        try rig.rounds(from: 21, bFirst: reading.bFirst)
        rig.expect(want, "after 0.7.8's removal")
        try rig.expectQuiet(from: 30)
    }

    @Test(arguments: SyncCases.some(based, LateArrival.allCases, [LatestEntry.join, .change, .merge, .removal],
                                    [(false, false), (false, true), (true, false), (true, true)], 8))
    private func anOlderOfflineAdditionThat078NeverReadStaysWhenItRemovesAnotherItem(
        _ given: (SyncedListKey, LateArrival, LatestEntry, (bFirst: Bool, cFirst: Bool))
    ) throws {
        let (list, arrival, latest, (bFirst, cFirst)) = given
        let order = "\(cFirst ? "C, then " : "")\(bFirst ? "B" : "A") first"
        var rig = try MixedRig(list, latest, "addition that arrived \(arrival.rawValue), \(order)")
        try rig.join(at: 20)
        let late = rig.unheld, c = rig.newer[rig.newer.count - 1]
        let view = rig.p.world.root.appendingPathComponent("view")
        probeCopyDrive(rig.p.drive, view)
        c.edit(at: pt(24)) { list.add(&$0, late) }
        if arrival == .onceButOverwritten {
            let report = c.sync(at: pt(24.2))
            try #require(report.uploaded.contains(list.key), "setup \(rig.what): C's addition is up (\(report.uploaded))")
            probeCopyDrive(view, rig.p.drive)
        }
        rig.p.a.edit(at: pt(25)) { list.remove(&$0, rig.second) }
        rig.p.a.sync(at: pt(25.2))
        rig.p.b.sync(at: pt(25.4))
        try rig.old.sync(at: pt(25.6))
        try #require(!list.items(rig.old.config).contains(rig.second), "setup \(rig.what): 0.7.8 read A's change (\(rig.held))")
        let want = Set(list.items(rig.old.config)).subtracting([list.gone]).union([late])
        if arrival == .beforeTheRemoval {
            let report = c.sync(at: pt(26))
            try #require(report.uploaded.contains(list.key), "setup \(rig.what): C's addition is up (\(report.uploaded))")
            if bFirst { rig.p.b.sync(at: pt(26.5)) }
        }
        try rig.olderRemoves(list.gone, at: 27)
        if cFirst { c.sync(at: pt(27.8)) }
        try rig.rounds(from: 28, bFirst: bFirst)
        if cFirst, arrival != .beforeTheRemoval {
            for item in want.sorted() { rig.expectKept(item, "after 0.7.8's removal") }
        } else {
            rig.expect(want, "after 0.7.8's removal")
        }
        try rig.expectQuiet(from: 40)
    }

    @Test(arguments: SyncCases.some(EditableItem.all, LatestEntry.allCases, Reading.all, [false, true], 9))
    private func anUnreadEditStaysWhen078UploadsAnUnrelatedChange(_ given: (EditableItem, LatestEntry, Reading, Bool)) throws {
        let (item, latest, reading, uploadsAgain) = given
        let rig = try MixedRig(item.list, latest, "unrelated change over an unread edit, \(reading.testDescription), again \(uploadsAgain)")
        let added = rig.unheld
        try #require(!added.isEmpty, "setup \(rig.what)")
        try upload(rig, reading) { item.set(&$0, item.name, item.theirs) }
        try rig.olderEdits(at: 20) { item.list.add(&$0, added) }
        if uploadsAgain {
            (reading.bFirst ? rig.p.b : rig.p.a).sync(at: pt(21))
            try rig.olderEdits(at: 22) { item.set(&$0, item.another, item.another.uppercased()) }
        }
        try rig.rounds(from: 23, bFirst: reading.bFirst)
        if latest == .join {
            for kept in item.list.start {
                let versions = rig.configs.map { config in item.list.items(config).filter { $0.lowercased() == kept.lowercased() }.count }
                expectProbe(versions.allSatisfy { $0 == 1 }, "\(rig.what): \(kept) is on every Mac once (\(rig.held))")
            }
        } else {
            expectVersion(rig, item, item.theirs, "after 0.7.8's unrelated change")
        }
        rig.expectKept(added, "after 0.7.8 added it")
        try rig.expectQuiet(from: 30)
    }

    @Test(arguments: SyncCases.some(EditableItem.all, LatestEntry.allCases, Reading.all))
    private func anEditOn078OfAnItemWhoseNewerEditItReadWins(_ given: (EditableItem, LatestEntry, Reading)) throws {
        let (item, latest, reading) = given
        let rig = try MixedRig(item.list, latest, "edit on 0.7.8 after reading, \(reading.testDescription)")
        try upload(rig, reading) { item.set(&$0, item.name, item.theirs) }
        try rig.old.sync(at: pt(19.8))
        try #require(item.read(rig.old.config, item.name) == item.theirs, "setup \(rig.what): 0.7.8 read the edit")
        try rig.olderEdits(at: 20) { item.set(&$0, item.name, item.saved) }
        try rig.rounds(from: 21, bFirst: reading.bFirst)
        expectVersion(rig, item, item.saved, "after 0.7.8's own edit")
        try rig.expectQuiet(from: 30)
    }

    @Test(arguments: SyncCases.some(based, LatestEntry.allCases, Reading.all))
    private func anUnreadRemovalStandsWhen078UploadsAnUnrelatedAddition(_ given: (SyncedListKey, LatestEntry, Reading)) throws {
        let (list, latest, reading) = given
        let rig = try MixedRig(list, latest, "unrelated addition over an unread removal, \(reading.testDescription)")
        let added = rig.unheld
        try #require(!added.isEmpty, "setup \(rig.what)")
        let want = Set(rig.held[0]).subtracting([list.gone]).union([added])
        try upload(rig, reading) { list.remove(&$0, list.gone) }
        try rig.olderEdits(at: 20) { list.add(&$0, added) }
        try rig.rounds(from: 21, bFirst: reading.bFirst)
        if latest == .join {
            for item in want.sorted() { rig.expectKept(item, "after 0.7.8's addition") }
        } else {
            rig.expect(want, "after 0.7.8's addition")
        }
        try rig.expectQuiet(from: 30)
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, LatestEntry.allCases.filter { $0 != .joinMerge }, Reading.all))
    private func anItemWhoseRemoval078ReadComesBackWhenItAddsItAgain(_ given: (SyncedListKey, LatestEntry, Reading)) throws {
        let (list, latest, reading) = given
        let rig = try MixedRig(list, latest, "added again on 0.7.8, \(reading.testDescription)")
        let want = Set(rig.held[0])
        try upload(rig, reading) { list.remove(&$0, list.gone) }
        try rig.old.sync(at: pt(19.8))
        try #require(!list.items(rig.old.config).contains(list.gone), "setup \(rig.what): 0.7.8 read the removal (\(rig.held))")
        try rig.olderEdits(at: 20) { list.add(&$0, list.gone) }
        try rig.rounds(from: 21, bFirst: reading.bFirst)
        rig.expect(want, "after 0.7.8 added it again")
        try rig.expectQuiet(from: 30)
    }

    @Test(arguments: SyncCases.some(EditableItem.all, [LatestEntry.join, .change, .merge, .removal], Reading.all, [(3, 12), (19, 0)]))
    private func anEditAndARemovalAmong20UploadsStandWhen078ThenUploadsAnUnrelatedAddition(
        _ given: (EditableItem, LatestEntry, Reading, (editAt: Int, removeAt: Int))
    ) throws {
        let (item, latest, reading, (editAt, removeAt)) = given
        let who = reading.bReadsBefore ? "A and B upload in turn" : "only A uploads"
        let rig = try MixedRig(item.list, latest, "20 uploads, \(who), the edit \(editAt), the removal \(removeAt), "
            + "\(reading.bFirst ? "B" : "A") syncs first after them")
        let added = rig.unheld, words = item.list.key != ICloudSync.commandsKey
        let want = Set(rig.held[0]).subtracting([item.list.gone]).union([added])
        var last = ""
        for index in 0..<20 {
            let uploader = reading.bReadsBefore && index % 2 == 1 ? rig.p.b : rig.p.a, minute = Double(20 + index)
            uploader.edit(at: pt(minute)) { config in
                if index == editAt {
                    item.set(&config, item.name, item.theirs)
                } else if index == removeAt {
                    item.list.remove(&config, item.list.gone)
                } else {
                    last = !words ? "version \(index)" : last == item.another.uppercased() ? item.another.lowercased() : item.another.uppercased()
                    item.set(&config, item.another, last)
                }
            }
            let report = uploader.sync(at: pt(minute + 0.2))
            try #require(report.uploaded.contains(item.list.key), "setup \(rig.what): upload \(index) (\(report.uploaded))")
            if reading.bReadsBefore { (index % 2 == 1 ? rig.p.a : rig.p.b).sync(at: pt(minute + 0.4)) }
        }
        try rig.olderEdits(at: 50) { item.list.add(&$0, added) }
        try rig.rounds(from: 51, bFirst: reading.bFirst)
        expectVersion(rig, item, item.theirs, "after 0.7.8's addition")
        let others = rig.configs.map { item.read($0, item.another) }
        expectProbe(others.allSatisfy { $0 == last }, "\(rig.what): the last edit of \(item.another) too (\(others))")
        expectProbe(rig.held.allSatisfy { Set($0.map { $0.lowercased() }) == Set(want.map { $0.lowercased() }) },
                    "\(rig.what): every Mac holds \(want.sorted()) (\(rig.held))")
        try rig.expectQuiet(from: 70)
    }
}
