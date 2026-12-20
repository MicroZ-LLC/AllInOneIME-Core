import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SyncListMergeRound3SnapshotAcceptanceTests {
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
