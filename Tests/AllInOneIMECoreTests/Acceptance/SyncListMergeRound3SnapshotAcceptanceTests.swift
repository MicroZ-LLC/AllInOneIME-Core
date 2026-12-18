import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3 of plan row 7 (a synced list keeps what each Mac added or removed), from the third
// independent review of MicroZ-LLC/AllInOneIME-Core#11 (at 575078b), finding 2. Written by an independent test author;
// the implementer may not edit them.
//
// Finding 2, "a concurrent Settings save can resurrect a command deleted on another Mac". B's run brings A's list (A
// added X) while Settings on B saves B's list (Y added) between the run's read and its read-back (`SaveMoment.
// duringTheRun`). The file ends with both (`ICloudSync.writeConfig`), the read-back finds it not as the run wrote it, and
// the key's record is `savedRecord`'s: the record from BEFORE the run (`ICloudSyncEngine+Lists.swift`), without X. B's
// next run takes what the run brought for B's own changes: A deletes X meanwhile, and B puts X back up as its
// "addition"; A edits an item again, and B puts A's earlier version back up as its "edit", stamped newer.
//
// Decided (the review's words): the record holds the cloud snapshot the write incorporated (what the run took from
// iCloud, as it is recorded when nothing is saved meanwhile), and what else the file holds (Settings' save) is tracked
// against it: it goes up next run as this Mac's change, merged item by item with whatever iCloud has by then.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`) with round 3's save moments (`SaveMoment`, `ProbeMac.sync(at:
// saving:_:)`); Settings' save is made on the file as it is at that moment (`ProbeMac.saveInSettings`).

@Suite(.serialized)
struct SyncListMergeRound3SnapshotAcceptanceTests {
    /// A adds X and syncs; B's run brings X while Settings on B adds Y; A deletes X and syncs; B syncs. Today B's record
    /// is from before X came, so X is B's "addition", and goes back up: X is back on both Macs.
    @Test(arguments: SyncedListKey.all, SaveMoment.duringTheRun)
    func anItemDeletedOnAnotherMacStaysDeletedAfterASaveDuringTheRunThatBroughtIt(_ list: SyncedListKey, _ moment: SaveMoment) throws {
        let p = SyncedPair(list, "r3-snap-\(moment)")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        let saved = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { list.add(&$0, list.y) } }, moment).saved
        try #require(saved && p.both(list.x) && p.has(list.y, on: p.b), "setup: B's run brought \(list.x), Settings saved \(list.y): \(p.report)")
        p.a.edit(at: pt(12)) { list.remove(&$0, list.x) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(list.key), Settings' save \(moment)"
        expectProbe(p.neither(list.x), "\(who): \(list.x), deleted on A after B got it, stays deleted (\(p.report))")
        expectProbe(p.both(list.y), "\(who): Settings' \(list.y) goes up (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
    }

    /// The same for an edit: A edits `alpha` and syncs; B's run brings that edit while Settings on B adds `epsilon`; A
    /// edits `alpha` again and syncs; B syncs. Today B takes A's first edit for its own (its record is from before it
    /// came) and puts it back up, stamped newer: A's second edit is lost on both Macs.
    @Test(arguments: SaveMoment.duringTheRun)
    func anEditBroughtByARunDuringASaveIsNotTakenForThisMacsOwn(_ moment: SaveMoment) throws {
        let p = SyncedPair(.commands, "r3-snapEdit-\(moment)")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10), SyncListMergeItemAcceptanceTests.edit("alpha", "first edit on A"))
        p.a.sync(at: pt(10))
        let saved = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { $0.customCommands.append(probeCommand("epsilon")) } }, moment).saved
        try #require(saved && p.b.command("alpha")?.prompt == "first edit on A" && p.has("epsilon", on: p.b), "setup: \(p.report)")
        p.a.edit(at: pt(12), SyncListMergeItemAcceptanceTests.edit("alpha", "second edit on A"))
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let prompts = "A: \(p.a.command("alpha")?.prompt ?? "-"), B: \(p.b.command("alpha")?.prompt ?? "-")"
        expectProbe(p.a.command("alpha")?.prompt == "second edit on A" && p.b.command("alpha")?.prompt == "second edit on A",
                    "\(moment): A's second edit, the newest, on both Macs (\(prompts))")
        expectProbe(p.both("epsilon"), "\(moment): Settings' epsilon goes up (\(p.report))")
    }

    // MARK: - Must not change (pass today)

    /// With no save during B's run, A's deletion of what it added holds on both Macs.
    @Test(arguments: SyncedListKey.all)
    func withNoSaveAnItemDeletedOnAnotherMacStaysDeleted(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r3-snapNone")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        try #require(p.both(list.x), "setup: \(p.report)")
        p.a.edit(at: pt(12)) { list.remove(&$0, list.x) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(p.neither(list.x), "\(list.key): \(list.x) stays deleted (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(list.key): nothing else lost (\(p.report))")
    }

    /// Settings' save just before B's run, or just after it: the deletion holds, and the save goes up.
    @Test(arguments: SyncedListKey.all, SaveMoment.outsideTheRun)
    func aSaveBeforeOrAfterTheRunKeepsTheDeletionAndGoesUp(_ list: SyncedListKey, _ moment: SaveMoment) throws {
        let p = SyncedPair(list, "r3-snapOut-\(moment)")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        let saved = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { list.add(&$0, list.y) } }, moment).saved
        try #require(saved && p.has(list.x, on: p.b) && p.has(list.y, on: p.b), "setup: \(p.report)")
        p.a.edit(at: pt(12)) { list.remove(&$0, list.x) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(p.neither(list.x), "\(list.key), \(moment): \(list.x) stays deleted (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key), \(moment): \(list.y) goes up (\(p.report))")
    }
}
