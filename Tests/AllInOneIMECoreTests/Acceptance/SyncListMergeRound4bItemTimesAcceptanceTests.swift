import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 4b of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of the round-4 fix (`git diff 83c8689..e64847d`, MicroZ-LLC/AllInOneIME-Core#11), finding B and what is left of
// round 4's finding 4. Written by an independent test author; the implementer may not edit them.
//
// Finding B, "merge loses an edit or revives a deletion" (`ICloudSync.listMerge` → `commonItems`). Since round 4 the
// common copy of a list both Macs changed is this Mac's record without the items either side changed since, by the
// item's time (`commonItems`: one put back to the version both had is a change all the same). It takes "the other Mac's
// time for the item is later than my record's" for "the other Mac changed it". But an entry that names no item's time
// makes each item as old as its list's stamp (`Entry.time(of:)`), and a change made on top of it names each item it left
// as it was with that stamp (`change` → `itemTimes`): later than the other Mac's record, though the item never changed.
// Such entries come from a Mac of the previous version (0.7.8, which writes no `itemsModified`); on this version alone,
// from a list as it joined put back up when iCloud lost settings.json (`plan`: `real` keeps neither the entry's base nor
// its items' times). Not from a rejoin, which the review named (`plan`, `.rejoining`, the `put` with no item's time): a
// list with a record rejoins as in a normal run (`mode(of:)`), its items' times carried (`change`), and the `put` is for
// one with no record that iCloud lacks too (else it is merged as a join's); the controls below show it. Both Macs' record
// is [alpha, beta, gamma] (at 4; or as A joined). B, offline, edits gamma (or deletes beta) at 8. A puts up such an entry
// at 10 (delta added; or its list as it joined, delta added at 10.5), then edits alpha at 12 on this version and syncs:
// its entry says beta and gamma were changed at 10. B syncs at 13: the common copy is empty, A's gamma (10) beats B's
// edit (8), and beta is an item A added. B's edit is lost on both Macs, or beta is back on both. At 83c8689 the common
// copy was the record: both of B's changes held.
// What the tests take as right: what each Mac changed holds as it did at 83c8689 (B's edit of gamma, B's deletion of
// beta, A's edit of alpha, A's delta). And what must keep holding (controls): an item put back and carried by a later
// change still wins by its time (round 4); an item a previous version's Mac really changed after this Mac's edit still
// wins (its time, the list's stamp, is the only one there is).
//
// Round 4's finding 4, in part: a list of one item. An entry names an item's time only when it is older than the list's
// stamp (`itemTimes`), so a list whose only item was just changed names none, and `commonItems` takes it for a previous
// version's: the common copy is the record, and an item put back to the version both had is no change (`listMerged`'s
// `newItems == oldItems`): the other Mac's older edit wins. Round 4's test has three items (the others name times).
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`), round 2's (`EditableItem`), round 3's
// (`SyncedPair.asThePreviousVersionLeftThem`) and round 4's (`SyncedPair.remote`, `twoEdits(of:)`). Nothing here touches
// iCloud, the user's config or the network.

/// How A puts up its list with `delta` added.
enum ListPutUp: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// As this version does: the entry names when each item it kept was last changed.
    case thisVersion
    /// A turned sync off, added `delta`, and turned it on again: the rejoin puts A's list up. A list with a record
    /// rejoins as in a normal run (`ICloudSync.mode(of:)`): its entry names its items' times, as `thisVersion`'s.
    case rejoin
    /// Both Macs ran the previous version (0.7.8): no item's time in A's entry, nor in either record; both upgrade right
    /// after.
    case previousVersion
    /// The review's trace: A ran the previous version and upgrades right after; B ran this version all along (its record
    /// names its items' times).
    case previousVersionOnA
    /// Both Macs only joined (their records the list as A put it up joining); iCloud lost settings.json; A's run puts
    /// its list back up as it is, with a real stamp and no item's time (`ICloudSync.plan`, `real`); then A adds `delta`.
    case afterICloudLostIt

    var testDescription: String { rawValue }

    /// The ways that leave an entry naming no item's time (A's list after it, so A's change on top of it).
    // OWNER DECISION pending: .previousVersion and .previousVersionOnA (an entry written by 0.7.8, which has no item
    // times) cannot hold without a format change (always writing `itemsModified`). They are left out here until the
    // owner chooses between that change and accepting the limit for the 0.7.8 transition.
    static let withoutItemTimes: [ListPutUp] = [.afterICloudLostIt]
    /// Those that don't.
    static let withItemTimes: [ListPutUp] = [.thisVersion, .rejoin]
}

/// B's change of the custom commands, made offline (no run) at 8.
enum OfflineListChange: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case editGamma
    case deleteBeta

    var testDescription: String { rawValue }

    func apply(_ config: inout Config) {
        switch self {
        case .editGamma: config.customCommands.update("gamma") { $0.prompt = "edited on B" }
        case .deleteBeta: config.customCommands.removeAll { $0.name == "beta" }
        }
    }

    func held(on mac: ProbeMac) -> Bool {
        switch self {
        case .editGamma: mac.command("gamma")?.prompt == "edited on B"
        case .deleteBeta: mac.command("beta") == nil
        }
    }
}

extension SyncedPair {
    /// A adds `name` at 10 and puts its list up (`how`).
    func aAdds(_ name: String, _ how: ListPutUp) throws {
        switch how {
        case .thisVersion, .previousVersion, .previousVersionOnA:
            a.edit(at: pt(10)) { $0.customCommands.append(probeCommand(name)) }
            a.sync(at: pt(10))
            if how == .previousVersion { try asThePreviousVersionLeftThem() }
            if how == .previousVersionOnA { try asThePreviousVersionLeftThem(onlyOn: a) }
        case .rejoin:
            a.edit(at: pt(9)) { $0.iCloudSync.enabled = false }
            let off = a.sync(at: pt(9))
            try #require(off.outcome == .off, "setup: A's sync is off (\(off.outcome))")
            a.edit(at: pt(10)) { $0.customCommands.append(probeCommand(name)) }
            a.edit(at: pt(10.5)) { $0.iCloudSync.enabled = true }
            a.sync(at: pt(10.5))
        case .afterICloudLostIt:
            try FileManager.default.removeItem(at: settingsURL)
            a.sync(at: pt(10))
            let back = try #require(remote?.entries[ICloudSync.commandsKey], "setup: A's run put the custom commands back up")
            try #require(back.stamp == ICloudSync.Stamp(modified: pt(10), by: a.state.macID), "setup: A's list back up at 10 (\(back.stamp))")
            a.edit(at: pt(10.5)) { $0.customCommands.append(probeCommand(name)) }
            a.sync(at: pt(10.5))
        }
        let theirs = try #require(remote?.entries[ICloudSync.commandsKey], "setup: iCloud has the custom commands")
        let names = theirs.value.flatMap { ICloudSync.decodes([CustomCommand].self, $0) }?.map(\.name) ?? []
        try #require(names.contains(name) && theirs.stamp.by == a.state.macID, "setup: A's list with \(name) is up (\(names), \(theirs.stamp))")
    }

    /// `mac`'s record and iCloud's settings.json as the previous version left them (`mac` ran it, and wrote the file
    /// last; it upgrades right now), the other Mac's record as this version left it.
    func asThePreviousVersionLeftThem(onlyOn mac: ProbeMac) throws {
        var state = try Self.object(at: mac.engine.stateURL).filter { Self.previousStateFields.contains($0.key) }
        if case let .object(entries)? = state["entries"] { state["entries"] = .object(Self.previousEntries(entries)) }
        try Self.write(state, to: mac.engine.stateURL)
        try Self.write(Self.previousEntries(try Self.object(at: settingsURL)), to: settingsURL)
    }

    /// Each Mac's custom commands, alpha's and gamma's prompts.
    var prompts: String {
        [a, b].map { "\($0.name): \(items($0)), alpha \($0.command("alpha")?.prompt ?? "-"), gamma \($0.command("gamma")?.prompt ?? "-")" }
            .joined(separator: "; ")
    }
}

extension EditableItem {
    /// The item alone in its list.
    var alone: EditableItem {
        let one = SyncedListKey(key: list.key, start: [name], x: list.x, y: list.y, gone: name, prepare: list.prepare, items: list.items,
                                add: list.add, remove: list.remove)
        return EditableItem(list: one, name: name, another: name, set: set, read: read, theirs: theirs, saved: saved)
    }
}

@Suite(.serialized)
struct SyncListMergeRound4bItemTimesAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests
    typealias Round4 = SyncListMergeRound4MergeAcceptanceTests

    /// B changes the list offline at 8 (`change`); A adds `delta` at 10 (`how`); A edits alpha at 12 and syncs; B syncs at
    /// 13. The pair after B's run.
    static func offlineChangeMeetsAChangeOnTop(of how: ListPutUp, _ change: OfflineListChange) throws -> SyncedPair {
        let p = SyncedPair(.commands, "r4b-onTop-\(how)-\(change)", stampedEdit: how != .afterICloudLostIt)
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(8)) { change.apply(&$0) }
        try p.aAdds("delta", how)
        p.a.edit(at: pt(12)) { $0.customCommands.update("alpha") { $0.prompt = "edited on A" } }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        return p
    }

    // MARK: - Finding B: a change on top of an entry that names no item's time

    /// The review's case (A's delta from the previous version), and the same on this version alone (iCloud lost
    /// settings.json, A put its joined list back): today B's edit of gamma (8) loses to A's gamma, which A never changed,
    /// and beta, deleted on B, is back on both Macs.
    @Test(arguments: ListPutUp.withoutItemTimes, OfflineListChange.allCases)
    func aChangeMadeOfflineHoldsAgainstAChangeOnTopOfAnEntryWithoutItemTimes(_ how: ListPutUp, _ change: OfflineListChange) throws {
        let p = try Self.offlineChangeMeetsAChangeOnTop(of: how, change)
        let who = "B: \(change) at 8, offline; A: delta at 10 (\(how)), alpha edited at 12"
        expectProbe(change.held(on: p.b), "\(who), after B's run: B's change holds on B (\(p.prompts))")
        p.settle(from: 14)
        expectProbe(change.held(on: p.a) && change.held(on: p.b), "\(who), after more runs: B's change on both Macs (\(p.prompts))")
        expectProbe([p.a, p.b].allSatisfy { $0.command("alpha")?.prompt == "edited on A" } && p.both("delta"),
                    "\(who): A's alpha and delta on both Macs (\(p.prompts))")
    }

    // MARK: - Must not change (pass today)

    /// The same with A's entry naming each item's time (A on this version all along, or after a rejoin, which the review
    /// counted among the entries without: a list with a record rejoins as in a normal run): B's change holds.
    @Test(arguments: ListPutUp.withItemTimes, OfflineListChange.allCases)
    func aChangeMadeOfflineHoldsAgainstAChangeOnTopOfAnEntryWithItemTimes(_ how: ListPutUp, _ change: OfflineListChange) throws {
        let p = try Self.offlineChangeMeetsAChangeOnTop(of: how, change)
        let who = "B: \(change) at 8, offline; A: delta at 10 (\(how)), alpha edited at 12"
        p.settle(from: 14)
        expectProbe(change.held(on: p.a) && change.held(on: p.b), "\(who): B's change on both Macs (\(p.prompts))")
        expectProbe([p.a, p.b].allSatisfy { $0.command("alpha")?.prompt == "edited on A" } && p.both("delta"),
                    "\(who): A's alpha and delta on both Macs (\(p.prompts))")
    }

    /// A Mac of the previous version really changed the item, after B's offline change of it: B edits gamma (or deletes
    /// beta) at 8; A, on 0.7.8, edits that item at 10 and syncs; both upgrade; A edits alpha at 12; B syncs at 13. A's
    /// edit, the newer (or an edit against a deletion), is on both Macs: the list's stamp is its only time, and it holds.
    /// B on the previous version too, or on this one all along.
    @Test(arguments: OfflineListChange.allCases, [ListPutUp.previousVersion, .previousVersionOnA])
    func anItemAPreviousVersionsMacChangedAfterThisMacStillWins(_ change: OfflineListChange, _ how: ListPutUp) throws {
        let p = SyncedPair(.commands, "r4b-previousNewer-\(change)-\(how)")
        try #require(p.ready, "setup: \(p.report)")
        let item = change == .editGamma ? "gamma" : "beta"
        p.b.edit(at: pt(8)) { change.apply(&$0) }
        p.a.edit(at: pt(10)) { $0.customCommands.update(item) { $0.prompt = "edited on the previous version" } }
        p.a.sync(at: pt(10))
        if how == .previousVersionOnA { try p.asThePreviousVersionLeftThem(onlyOn: p.a) } else { try p.asThePreviousVersionLeftThem() }
        p.a.edit(at: pt(12)) { $0.customCommands.update("alpha") { $0.prompt = "edited on A" } }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let edited = [p.a, p.b].map { "\($0.name): \($0.command(item)?.prompt ?? "-")" }
        expectProbe([p.a, p.b].allSatisfy { $0.command(item)?.prompt == "edited on the previous version" },
                    "\(change), \(how): A's edit of \(item) at 10 on both Macs (\(edited); \(p.prompts))")
        expectProbe([p.a, p.b].allSatisfy { $0.command("alpha")?.prompt == "edited on A" }, "\(change), \(how): A's alpha on both Macs (\(p.prompts))")
    }

    /// An item put back, then carried along by a later change of another item: A edits the item at 10 and syncs; B edits
    /// it at 11, not synced; A puts the version both had back at 12 and syncs, then adds `x` at 12.5 and syncs; B syncs at
    /// 13. A's version at 12 is on both Macs (round 4: its time decides).
    @Test(arguments: EditableItem.all)
    func anItemPutBackThenCarriedByAnotherChangeStillWinsOverAnOlderEdit(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r4b-putBackCarried")
        let common = try #require(item.read(p.a.config, item.name), "setup: \(p.report)")
        try #require(p.ready && item.read(p.b.config, item.name) == common, "setup: \(p.report)")
        let edits = Round4.twoEdits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, edits.a) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, edits.b) }
        p.a.edit(at: pt(12)) { item.set(&$0, item.name, common) }
        p.a.sync(at: pt(12))
        p.a.edit(at: pt(12.5)) { item.list.add(&$0, item.list.x) }
        p.a.sync(at: pt(12.5))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == common && item.read(p.b.config, item.name) == common,
                    "\(item.list.key): A's version at 12 (\(common)) over B's edit at 11 (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(item.list.key): A's \(item.list.x) kept (\(p.report))")
    }

    // MARK: - Round 4's finding 4: a list of one item

    /// Round 4's case with the item alone in its list: A edits it at 10 and syncs; B edits it at 11, not synced; A puts the
    /// version both had back at 12 and syncs; B syncs at 13. Today no entry names a time, and B's edit (11) wins over A's
    /// (12) on both Macs.
    @Test(arguments: EditableItem.all)
    func anItemPutBackInAListOfOneLastWinsOverAnOlderEdit(_ item: EditableItem) throws {
        let one = item.alone
        let p = SyncedPair(one.list, "r4b-one-putBack")
        let common = try #require(one.read(p.a.config, one.name), "setup: \(p.report)")
        try #require(p.items(p.a) == [one.name] && p.items(p.b) == [one.name], "setup: the item alone on both Macs: \(p.report)")
        let edits = Round4.twoEdits(of: one)
        p.a.edit(at: pt(10)) { one.set(&$0, one.name, edits.a) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { one.set(&$0, one.name, edits.b) }
        p.a.edit(at: pt(12)) { one.set(&$0, one.name, common) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(one.read(p.a.config, one.name) == common && one.read(p.b.config, one.name) == common,
                    "\(one.list.key), one item: A's version at 12 (\(common)) over B's edit at 11 (\(Times.versions(of: one, p.a, p.b)))")
    }

    /// Must not change (passes today): alone in its list, put back before the other Mac's edit, the item takes that edit.
    @Test(arguments: EditableItem.all)
    func anItemPutBackInAListOfOneBeforeANewerEditTakesTheNewerEdit(_ item: EditableItem) throws {
        let one = item.alone
        let p = SyncedPair(one.list, "r4b-one-putBackOlder")
        let common = try #require(one.read(p.a.config, one.name), "setup: \(p.report)")
        try #require(p.items(p.a) == [one.name] && p.items(p.b) == [one.name], "setup: the item alone on both Macs: \(p.report)")
        let edits = Round4.twoEdits(of: one)
        p.a.edit(at: pt(10)) { one.set(&$0, one.name, edits.a) }
        p.a.sync(at: pt(10))
        p.a.edit(at: pt(11)) { one.set(&$0, one.name, common) }
        p.a.sync(at: pt(11))
        p.b.edit(at: pt(12)) { one.set(&$0, one.name, edits.b) }
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(one.read(p.a.config, one.name) == edits.b && one.read(p.b.config, one.name) == edits.b,
                    "\(one.list.key), one item: B's edit at 12 on both Macs (\(Times.versions(of: one, p.a, p.b)))")
    }
}
