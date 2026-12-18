import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 2 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 (quality079/sync-list-merge/core11-review-1.md, finding 1). Written by an
// independent test author; the implementer may not edit them.
//
// Finding 1, "a waiting run forgets the common list": while iCloud's settings.json hasn't come down (a placeholder), a
// run can neither read nor write it, yet a normal run records this Mac's edited list as synced (`ICloudSync.plan`, the
// `remote == nil` branch of `.normal`: `plan.entries[key] = mine`). When the file arrives, this Mac's list equals its
// record, so no 3-way merge runs: the newer whole list wins, and either the other Mac's change or this Mac's pending one
// is lost (or an item removed here comes back). The common copy (the merge's base) must stay the list as both Macs last
// synced it until this Mac's change has gone up.
//
// The rig is round 1's (`SyncedPair`: two Macs that synced the list with a real stamped change; `ProbeMac`). The Mac that
// waits sees its own view of iCloud Drive in which settings.json is only iCloud's placeholder (".settings.json.icloud",
// as `ICloudSyncFolder.read` reports a file not downloaded); "the file arrives" is the Mac seeing the shared drive again.

extension ProbeWorld {
    /// A view of iCloud Drive in which settings.json hasn't come down yet: only its placeholder is there.
    func waitingView(_ name: String) throws -> URL {
        let url = root.appendingPathComponent("drives/" + name)
        let folder = url.appendingPathComponent(ICloudSync.folderName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("bplist00 placeholder".utf8).write(to: folder.appendingPathComponent(ICloudSyncFolder.placeholderName(of: ICloudSync.settingsFile)))
        return url
    }
}

extension SyncedPair {
    /// The Mac that waits and the other one: A and B, or (`waiterIsA` false) the roles swapped.
    func roles(_ waiterIsA: Bool) -> (waiter: ProbeMac, other: ProbeMac) { waiterIsA ? (a, b) : (b, a) }

    /// `mac`'s run at `at` with settings.json not downloaded yet; the run must say it waits (the setup held).
    func waitingRun(_ mac: ProbeMac, at: Date) throws {
        let view = try world.waitingView("\(mac.name)-waiting-\(at.timeIntervalSince1970)")
        mac.use(drive: view)
        let report = mac.sync(at: at)
        mac.use(drive: drive)
        try #require(report.outcome == .waiting, "setup: the run with a placeholder says \(report.outcome)")
    }

    /// Runs both Macs, in turn, a few rounds from `minute`, the other Mac first.
    func settle(_ first: ProbeMac, _ second: ProbeMac, from minute: Double) {
        for i in 0..<3 {
            first.sync(at: pt(minute + Double(2 * i)))
            second.sync(at: pt(minute + Double(2 * i) + 1))
        }
    }

    var settingsText: String {
        (try? String(contentsOf: drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)"), encoding: .utf8)) ?? "<none>"
    }
}

@Suite(.serialized)
struct SyncListMergeRound2WaitingAcceptanceTests {
    // MARK: - The file arrives in the next run

    /// The waiting Mac adds X while settings.json is a placeholder; the other Mac adds Y and syncs. The file arrives in the
    /// waiting Mac's next run. Either edit the newer (`waiterIsNewer`), either Mac the one that waits (`waiterIsA`). Today
    /// the waiting run recorded X's list as synced: the next run doesn't merge, and the newer whole list wins (Y lost when
    /// the waiting Mac's edit is the newer, X lost when the other's is).
    @Test(arguments: SyncedListKey.all, [true, false])
    func anAdditionMadeWhileSettingsWaitsIsMergedWhenTheFileArrives(_ list: SyncedListKey, _ waiterIsNewer: Bool) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(list, "wait1-\(waiterIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (w, o) = p.roles(waiterIsA)
            w.edit(at: pt(waiterIsNewer ? 13 : 11)) { list.add(&$0, list.x) }
            try p.waitingRun(w, at: pt(13.5))
            o.edit(at: pt(12)) { list.add(&$0, list.y) }
            o.sync(at: pt(12))
            w.sync(at: pt(14))  // settings.json is here now
            p.settle(o, w, from: 15)
            let who = "\(list.key), \(w.name) waited, its edit the \(waiterIsNewer ? "newer" : "older")"
            expectProbe(p.both(list.x), "\(who): the waiting Mac's \(list.x) is kept on both Macs (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) is kept on both Macs (\(p.report))")
            expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        }
    }

    /// The edit made while waiting was a removal: it stays removed when the other Mac added an item meanwhile. Today
    /// either the removed item comes back (the other Mac's list the newer) or the other Mac's addition is lost.
    @Test(arguments: SyncedListKey.all, [true, false])
    func aRemovalMadeWhileSettingsWaitsIsMergedWhenTheFileArrives(_ list: SyncedListKey, _ waiterIsNewer: Bool) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(list, "wait-rm-\(waiterIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (w, o) = p.roles(waiterIsA)
            w.edit(at: pt(waiterIsNewer ? 13 : 11)) { list.remove(&$0, list.gone) }
            try p.waitingRun(w, at: pt(13.5))
            o.edit(at: pt(12)) { list.add(&$0, list.y) }
            o.sync(at: pt(12))
            w.sync(at: pt(14))
            p.settle(o, w, from: 15)
            let who = "\(list.key), \(w.name) waited, its removal the \(waiterIsNewer ? "newer" : "older")"
            expectProbe(p.neither(list.gone), "\(who): \(list.gone) removed while waiting stays removed (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) is kept on both Macs (\(p.report))")
        }
    }

    // MARK: - The file arrives after two more local edits

    /// The waiting Mac adds X (a waiting run), then removes an item (another waiting run), then removes one more; only
    /// then the file arrives. The other Mac added Y meanwhile. Today the record is the list of the last waiting run, so
    /// the merge's base already holds X: X, which iCloud never had, counts as removed there and goes, and the item
    /// removed in the second waiting run comes back from the other Mac's list.
    @Test(arguments: SyncedListKey.all)
    func editsMadeOverSeveralWaitingRunsAreMergedWhenTheFileArrives(_ list: SyncedListKey) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(list, "wait3-\(waiterIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (w, o) = p.roles(waiterIsA)
            let last = list.start.last!
            w.edit(at: pt(11)) { list.add(&$0, list.x) }
            try p.waitingRun(w, at: pt(11.5))
            o.edit(at: pt(12)) { list.add(&$0, list.y) }
            o.sync(at: pt(12))
            w.edit(at: pt(13)) { list.remove(&$0, list.gone) }
            try p.waitingRun(w, at: pt(13.5))
            w.edit(at: pt(14)) { list.remove(&$0, last) }
            w.sync(at: pt(15))  // here at last
            p.settle(o, w, from: 16)
            let who = "\(list.key), \(w.name) waited"
            expectProbe(p.both(list.x), "\(who): \(list.x), added in the first waiting run, is kept (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) is kept (\(p.report))")
            expectProbe(p.neither(list.gone), "\(who): \(list.gone), removed in the second waiting run, stays removed (\(p.report))")
            expectProbe(p.neither(last), "\(who): \(last), removed after the last waiting run, stays removed (\(p.report))")
        }
    }

    // MARK: - Must not change

    /// The placeholder never arrives: the waiting Mac keeps its edit, writes nothing in iCloud, and the other Mac's list
    /// and the shared settings.json stay as they were. (Passes today.)
    @Test(arguments: SyncedListKey.all)
    func whileTheFileNeverArrivesNothingIsLostHereAndNothingGoesUp(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "wait-never")
        try #require(p.ready, "setup: \(p.report)")
        let before = p.settingsText
        p.a.edit(at: pt(11)) { list.add(&$0, list.x) }
        let view = try p.world.waitingView("never")
        p.a.use(drive: view)
        for minute in [11.5, 12.5, 13.5] {
            let report = p.a.sync(at: pt(minute))
            expectProbe(report.outcome == .waiting && report.uploaded.isEmpty, "\(list.key): \(report.outcome), up \(report.uploaded)")
        }
        p.b.sync(at: pt(14))
        expectProbe(p.has(list.x, on: p.a), "\(list.key): the waiting Mac keeps its \(list.x) (\(p.report))")
        expectProbe(!p.has(list.x, on: p.b), "\(list.key): nothing went to the other Mac (\(p.report))")
        expectProbe(p.settingsText == before, "\(list.key): the shared settings.json is as it was")
        let names = (try FileManager.default.contentsOfDirectory(atPath: view.appendingPathComponent(ICloudSync.folderName).path)).sorted()
        expectProbe(names == [ICloudSyncFolder.placeholderName(of: ICloudSync.settingsFile)], "\(list.key): nothing written over the placeholder: \(names)")
    }

    /// Only the waiting Mac changed the list: when the file arrives, its change goes up whole. (Passes today.)
    @Test(arguments: SyncedListKey.all)
    func anEditMadeWhileWaitingGoesUpWhenTheFileArrives(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "wait-alone")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(11)) { list.add(&$0, list.x); list.remove(&$0, list.gone) }
        try p.waitingRun(p.a, at: pt(11.5))
        p.a.sync(at: pt(12))
        p.settle(p.b, p.a, from: 13)
        expectProbe(p.both(list.x) && p.neither(list.gone), "\(list.key): \(p.report)")
        expectProbe(p.items(p.a) == p.items(p.b), "\(list.key): the same list on both (\(p.report))")
    }

    /// Only the other Mac changed the list while this one waited (no edit here): its list arrives as it is. (Passes today.)
    @Test(arguments: SyncedListKey.all)
    func withNoEditHereTheOtherMacsListArrivesAfterTheWait(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "wait-none")
        try #require(p.ready, "setup: \(p.report)")
        try p.waitingRun(p.a, at: pt(11))
        p.b.edit(at: pt(12)) { list.add(&$0, list.y); list.remove(&$0, list.gone) }
        p.b.sync(at: pt(12))
        p.a.sync(at: pt(13))
        expectProbe(p.both(list.y) && p.neither(list.gone), "\(list.key): \(p.report)")
        expectProbe(p.items(p.a) == p.items(p.b), "\(list.key): the same list on both (\(p.report))")
    }
}
