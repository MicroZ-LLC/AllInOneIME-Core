import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 6 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of the round-5 fix (`git diff c0e2a1d..fc0b192`, MicroZ-LLC/AllInOneIME-Core#11), finding A, "an upload
// dropped in an overlap leaves the record from before the run". Written by an independent test author; the implementer
// may not edit them.
//
// Since round 5 a run writes its entries into settings.json as it is at the run's end (`ICloudSyncEngine.settingsNow`):
// the entry of a key another Mac's run wrote since this run read the file isn't put over it, and this Mac's record of
// the key is the one from before the run (`plan.entries[key] = state.entries[key]`), so that the next run finds this
// Mac's change still to go up. But the same run has already written config.json (what it took from iCloud, a list
// merged with iCloud's) and taken that write for its own (`State.ownConfigWrite`). So the next run:
// - finds this Mac's change but no time for it: the config file's date is the run's own write (`configChangeDate` is
//   nil), and the change is stamped with the next run's time. A setting, or a list item, changed on both Macs then
//   goes to this Mac's change though it is the older one: the other Mac's newer edit is lost on both Macs. At c0e2a1d
//   this Mac's write put its older entry over the other Mac's, whose next run put its own, the newer, back up: it held.
// - takes what the run brought from iCloud into config.json (an item the other Mac added, merged in with this Mac's own
//   change) for a change of this Mac's, made on top of the record from before the run, which lacks it. The other Mac
//   deleted that item meanwhile (its run is the one that went in the window): the item is back on both Macs. This is
//   what `savedRecord` rules out for a Settings save that meets the run's write: "never the record from before the run
//   ... what the run brought would pass for this Mac's own change ... and come back after another Mac deleted it". (At
//   c0e2a1d it came back too, A's write putting it up over B's deletion: round 5's overlap finding, in a shape its fix
//   left open.)
//
// What the tests take as right: the newer edit of a setting or of a list item wins on both Macs, as with no overlap;
// an item the other Mac deleted stays deleted; this Mac's own change holds.
//
// The overlap is round 5's (`ProbeMac.sync(at:meanwhile:)`: B's whole run goes as A's run writes config.json, after A
// read settings.json and before A writes it). The rig is round 1's (`SyncedPair`, `SyncedListKey`), round 2's
// (`EditableItem`) and round 4's (`twoEdits(of:)`). Nothing here touches iCloud, the user's config or the network.

@Suite(.serialized)
struct SyncListMergeRound6OverlapAcceptanceTests {
    typealias Round4 = SyncListMergeRound4MergeAcceptanceTests

    /// B sets `maxTokens` and syncs at 9 (so that A's run at 11 writes config.json); A makes `aChange` at `aAt` and B
    /// `bChange` at `bAt`, neither syncing; A's run at 11, during which B's whole run at 11 goes (both read the same
    /// settings.json) and puts `key` up. The pair after A's run.
    static func overlapping(_ list: SyncedListKey, _ name: String, key: String, aAt: Double, _ aChange: (inout Config) -> Void,
                            bAt: Double, _ bChange: (inout Config) -> Void) throws -> SyncedPair {
        let p = SyncedPair(list, name)
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.maxTokens = 3000 }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(aAt), aChange)
        p.b.edit(at: pt(bAt), bChange)
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) { bsRun = p.b.sync(at: pt(11)) }
        try #require(went, "setup: B's run went between A's read of settings.json and A's write (A took maxTokens)")
        try #require(bsRun?.uploaded.contains(key) == true, "setup: B's run put \(key) up (\(bsRun?.uploaded ?? []))")
        try #require(p.a.config.maxTokens == 3000, "setup: A's run took B's maxTokens")
        return p
    }

    /// A's temperature at 10 (or 10.5: `aIsNewer`), B's at 10.5 (or 10), the runs overlapping; then both run a few
    /// times. Each Mac's temperature.
    static func temperatureOnBothMacs(_ aIsNewer: Bool) throws -> (a: Double?, b: Double?) {
        let p = try overlapping(.commands, "r6-overlap-setting-\(aIsNewer)", key: "temperature",
                                aAt: aIsNewer ? 10.5 : 10, { $0.temperature = 0.5 }, bAt: aIsNewer ? 10 : 10.5, { $0.temperature = 0.7 })
        p.settle(from: 12)
        return (p.a.config.temperature, p.b.config.temperature)
    }

    /// The item edited on A at 10 (or 10.5: `aIsNewer`) and on B at 10.5 (or 10), the runs overlapping; then both run a
    /// few times. The pair, and A's and B's versions of the item.
    static func itemEditedOnBothMacs(_ item: EditableItem, _ aIsNewer: Bool) throws -> (p: SyncedPair, a: String, b: String) {
        let edits = Round4.twoEdits(of: item)
        let p = try overlapping(item.list, "r6-overlap-item-\(aIsNewer)", key: item.list.key,
                                aAt: aIsNewer ? 10.5 : 10, { item.set(&$0, item.name, edits.a) },
                                bAt: aIsNewer ? 10 : 10.5, { item.set(&$0, item.name, edits.b) })
        p.settle(from: 12)
        return (p, edits.a, edits.b)
    }

    static func versions(of item: EditableItem, _ p: SyncedPair) -> String {
        [p.a, p.b].map { "\($0.name): \(item.read($0.config, item.name) ?? "-")" }.joined(separator: ", ")
    }

    // MARK: - The other Mac's newer edit, made in the window, loses to this Mac's older one

    /// The review's case (a): A sets the temperature to 0.5 at 10, B to 0.7 at 10.5; A's run at 11 drops its upload (B's
    /// run wrote the temperature in the window), and its next run stamps A's 0.5 with its own time (12). Today A's older
    /// 0.5 is on both Macs.
    @Test func aSettingChangedOnBothMacsTakesTheNewerEditWhenTheOtherMacsRunGoesInTheWindow() throws {
        let (a, b) = try Self.temperatureOnBothMacs(false)
        expectProbe(a == 0.7 && b == 0.7, "B's 0.7 at 10.5, the newer edit, on both Macs (A \(a ?? -1), B \(b ?? -1))")
    }

    /// The same with a list item (a command's prompt, a hidden word's or an English word's case): A edits it at 10, B at
    /// 10.5. Today A's older edit, named with the time of A's next run, is on both Macs.
    @Test(arguments: EditableItem.all)
    func anItemEditedOnBothMacsTakesTheNewerEditWhenTheOtherMacsRunGoesInTheWindow(_ item: EditableItem) throws {
        let (p, _, newer) = try Self.itemEditedOnBothMacs(item, false)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key): B's edit at 10.5 (\(newer)), the newer, on both Macs (\(Self.versions(of: item, p)))")
        expectProbe(item.list.start.allSatisfy { start in [p.a, p.b].allSatisfy { mac in
            p.items(mac).contains { $0.lowercased() == start.lowercased() } } }, "\(item.list.key): nothing else lost (\(p.report))")
    }

    // MARK: - An item the run brought, deleted on the other Mac in the window, comes back

    /// The review's case (b): B adds `y` at 9 and syncs; A adds `x` at 10; B deletes `y` at 10.5; A's run at 11 merges
    /// `y` into A's list (config.json written), and B's run, which puts B's deletion up, goes in the window. A's upload is
    /// dropped and its record is the one from before the run, without `y`: its next run takes `y` for an addition of
    /// A's. Today `y` is back on both Macs, for every synced list.
    @Test(arguments: SyncedListKey.all)
    func anItemTheRunBroughtStaysDeletedWhenTheOtherMacDeletesItInTheWindow(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r6-overlap-deleted")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(9))
        try #require(p.has(list.y, on: p.b), "setup: B has \(list.y) (\(p.report))")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.b.edit(at: pt(10.5)) { list.remove(&$0, list.y) }
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) { bsRun = p.b.sync(at: pt(11)) }
        try #require(went, "setup: A's run wrote config.json (\(list.y) merged in), B's run went between A's read and A's write")
        try #require(bsRun?.uploaded.contains(list.key) == true, "setup: B's run put its deletion up (\(bsRun?.uploaded ?? []))")
        try #require(p.has(list.y, on: p.a) && p.has(list.x, on: p.a), "setup: A's run merged \(list.y) in with A's \(list.x) (\(p.report))")
        p.settle(from: 12)
        let who = "\(list.key), B's run in A's window"
        expectProbe(p.neither(list.y), "\(who): \(list.y), deleted on B at 10.5, stays deleted on both Macs (\(p.report))")
        expectProbe(p.both(list.x), "\(who): A's \(list.x) on both Macs (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "\(who): the same list on both Macs (\(p.report))")
    }

    // MARK: - Must not change (pass today)

    /// A's edit of the setting the newer one (A at 10.5, B at 10), the runs overlapping the same way: A's 0.5 on both Macs.
    @Test func aSettingChangedOnBothMacsTakesThisMacsNewerEditWhenTheOtherMacsRunGoesInTheWindow() throws {
        let (a, b) = try Self.temperatureOnBothMacs(true)
        expectProbe(a == 0.5 && b == 0.5, "A's 0.5 at 10.5, the newer edit, on both Macs (A \(a ?? -1), B \(b ?? -1))")
    }

    /// A's edit of the item the newer one (A at 10.5, B at 10), the runs overlapping the same way: A's on both Macs.
    @Test(arguments: EditableItem.all)
    func anItemEditedOnBothMacsTakesThisMacsNewerEditWhenTheOtherMacsRunGoesInTheWindow(_ item: EditableItem) throws {
        let (p, newer, _) = try Self.itemEditedOnBothMacs(item, true)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key): A's edit at 10.5 (\(newer)), the newer, on both Macs (\(Self.versions(of: item, p)))")
    }

    /// The same changes as (b) with no overlap: A's run at 11 brings `y` in, B's run at 11.5 puts its deletion up merged
    /// with A's list. `y` stays deleted and `x` holds on both Macs.
    @Test(arguments: SyncedListKey.all)
    func anItemTheRunBroughtStaysDeletedWhenTheOtherMacDeletesItAfterTheRun(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r6-overlap-deletedAfter")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.b.edit(at: pt(10.5)) { list.remove(&$0, list.y) }
        p.a.sync(at: pt(11))
        try #require(p.has(list.y, on: p.a), "setup: A's run merged \(list.y) in (\(p.report))")
        p.b.sync(at: pt(11.5))
        p.settle(from: 12)
        expectProbe(p.neither(list.y), "\(list.key): \(list.y), deleted on B at 10.5, stays deleted on both Macs (\(p.report))")
        expectProbe(p.both(list.x), "\(list.key): A's \(list.x) on both Macs (\(p.report))")
    }
}
