import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 6 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of the round-5 fix (`git diff c0e2a1d..fc0b192`, MicroZ-LLC/AllInOneIME-Core#11), finding B, "a deletion made
// on top of a list a 0.7.8 Mac took is undone by another Mac's change". Written by an independent test author; the
// implementer may not edit them.
//
// Since round 5, a change made on top of an entry that names no item's time (a record 0.7.8 left) names each item it
// kept as it was with `ICloudSync.unknownTime` (1970), whose meaning is that another Mac tells by its value whether it
// changed it (`timedByValue`). But only iCloud's entry is timed by value (`listMerge` → `timedByValue(theirs, on:
// record)`); this Mac's own record, which names those items 1970, isn't. `commonItems` leaves an item out of the common
// copy when a side's time for it is later than the record's, and any real time is later than 1970. So when the other
// Mac, on this version all along, puts up a change of the list that carries the item's real time (from its own record:
// when the item last changed, before all this), the item counts as changed there though it never was, this Mac's
// deletion of it doesn't apply (`listMerged` keeps the other Mac's version), and the item is back on both Macs.
//
// The review's trace, in the rig's names (B is the review's C): B, on this version, edits gamma at 7 and syncs; A, then
// on 0.7.8, takes B's list at 8 (its record names no item's time) and upgrades. A adds delta at 10 and syncs: its entry
// and its record name alpha, beta and gamma 1970. B adds epsilon at 11, before it has seen A's list, and its run at 11.5
// merges it with A's: gamma goes up with its time from B's record, 7. A deletes gamma and syncs: today gamma is back on
// both Macs, whether A's deletion is the newer change (made at 12) or the older one (made at 11.2, synced after B's
// run). It is the 0.7.8 transition the maintainer asked round 5 to close ("an entry written by 0.7.8 and carried on by
// a 0.7.9 Mac cannot lose an offline edit or revive a deletion"), met from the other side. (At c0e2a1d, whose change
// named such an item with its list's stamp, 7 here, the deletion held; round 4b's 0.7.8 cases failed there instead.)
//
// Decided (the review's fix direction): an item whose time in this Mac's record isn't known (1970) is judged by its
// value, as `timedByValue` judges iCloud's: a side that holds the version the record has didn't change it.
//
// What must keep holding (controls, pass today): A on this version all along, the deletion holds; B really edited gamma
// at 11, the edit is kept against the deletion (an edit is never lost to a removal); A's deletion synced before B's run.
//
// The rig is round 1's (`SyncedPair`), round 3's (`SyncedPair.previousStateFields`, `previousEntries`, `object(at:)`,
// `write(_:to:)`, `ProbeMac.command`, `[CustomCommand].update`) and round 4's (`SyncedPair.remote`). Only the previous
// version's record is written by hand, in the format that version writes. Nothing here touches iCloud, the user's config
// or the network.

extension SyncedPair {
    /// `mac`'s record as the previous version (0.7.8) left it, having taken iCloud's settings.json as another Mac of this
    /// version wrote it (a run that only takes writes no settings.json); `mac` upgrades right now.
    func asThePreviousVersionLeftTheRecord(of mac: ProbeMac) throws {
        var state = try Self.object(at: mac.engine.stateURL).filter { Self.previousStateFields.contains($0.key) }
        if case let .object(entries)? = state["entries"] { state["entries"] = .object(Self.previousEntries(entries)) }
        try Self.write(state, to: mac.engine.stateURL)
    }
}

/// When A's deletion of gamma is made, B's merge carrying gamma being put up at 11.5.
enum DeletionTime: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// At 12, after B's run: A's list the newer.
    case afterTheOtherMacsMerge
    /// At 11.2, before B's run (A synced at 12): A's list the older.
    case beforeTheOtherMacsMerge

    var testDescription: String { rawValue }

    var at: Double { self == .afterTheOtherMacsMerge ? 12 : 11.2 }
}

@Suite(.serialized)
struct SyncListMergeRound6TransitionAcceptanceTests {
    /// B edits gamma at 7 and syncs; A takes it at 8 (as 0.7.8 when `previousVersionOnA`, then upgrades); A adds delta at
    /// 10 and syncs. The pair.
    static func aTookBsListAndAddedDelta(_ name: String, previousVersionOnA: Bool) throws -> SyncedPair {
        let p = SyncedPair(.commands, name)
        try #require(p.items(p.a) == ["alpha", "beta", "gamma"] && p.items(p.b) == ["alpha", "beta", "gamma"], "setup: \(p.report)")
        p.b.edit(at: pt(7)) { $0.customCommands.update("gamma") { $0.prompt = "edited on B" } }
        p.b.sync(at: pt(7))
        p.a.sync(at: pt(8))
        try #require(p.a.command("gamma")?.prompt == "edited on B", "setup: A took B's gamma (\(p.a.command("gamma")?.prompt ?? "-"))")
        if previousVersionOnA { try p.asThePreviousVersionLeftTheRecord(of: p.a) }
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.a.sync(at: pt(10))
        let theirs = try #require(p.remote?.entries[ICloudSync.commandsKey], "setup: iCloud has the custom commands")
        let names = theirs.value.flatMap { ICloudSync.decodes([CustomCommand].self, $0) }?.map(\.name) ?? []
        try #require(names == ["alpha", "beta", "gamma", "delta"] && theirs.stamp.by == p.a.state.macID,
                     "setup: A's list with delta is up (\(names), \(theirs.stamp))")
        return p
    }

    /// From `aTookBsListAndAddedDelta`: B makes `bChange` at 11 and syncs at 11.5 (its run merges it with A's list); A
    /// deletes gamma at `deletion.at` and syncs at 12; then both run a few times. The pair.
    static func aDeletesGammaAfterBsMerge(_ name: String, previousVersionOnA: Bool, _ deletion: DeletionTime,
                                          b bChange: (inout Config) -> Void) throws -> SyncedPair {
        let p = try aTookBsListAndAddedDelta(name, previousVersionOnA: previousVersionOnA)
        p.b.edit(at: pt(11), bChange)
        if deletion == .beforeTheOtherMacsMerge { p.a.edit(at: pt(deletion.at)) { $0.customCommands.removeAll { $0.name == "gamma" } } }
        p.b.sync(at: pt(11.5))
        try #require(p.has("delta", on: p.b), "setup: B's run merged A's delta in (\(p.report))")
        if deletion == .afterTheOtherMacsMerge { p.a.edit(at: pt(deletion.at)) { $0.customCommands.removeAll { $0.name == "gamma" } } }
        p.a.sync(at: pt(12))
        p.settle(from: 13)
        return p
    }

    static func addEpsilon(_ c: inout Config) { c.customCommands.append(probeCommand("epsilon")) }

    static func prompts(_ p: SyncedPair) -> String {
        [p.a, p.b].map { "\($0.name): \(p.items($0)), gamma \($0.command("gamma")?.prompt ?? "-")" }.joined(separator: "; ")
    }

    // MARK: - Finding B: a deletion on top of a list a 0.7.8 Mac took

    /// The review's case: A took B's list on 0.7.8 and added delta on this version; B adds epsilon (its merge carries
    /// gamma's time from B's record, 7, over A's 1970); A deletes gamma. Today gamma is back on both Macs.
    @Test(arguments: DeletionTime.allCases)
    func aDeletionHoldsAgainstAnItemsTimeTheOtherMacCarriedOverThisMacsUnknownOne(_ deletion: DeletionTime) throws {
        let p = try Self.aDeletesGammaAfterBsMerge("r6-transition-\(deletion)", previousVersionOnA: true, deletion, b: Self.addEpsilon)
        let who = "A on 0.7.8 took B's list, then delta at 10; B: epsilon at 11, merged at 11.5; A deletes gamma (\(deletion))"
        expectProbe(p.neither("gamma"), "\(who): gamma stays deleted on both Macs (\(Self.prompts(p)))")
        expectProbe(["alpha", "beta", "delta", "epsilon"].allSatisfy(p.both), "\(who): everything else on both Macs (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "\(who): the same list on both Macs (\(p.report))")
    }

    // MARK: - Must not change (pass today)

    /// The same with A on this version all along (its record names gamma's time, 7): the deletion holds.
    @Test(arguments: DeletionTime.allCases)
    func aDeletionHoldsWhenThisMacWasOnThisVersionAllAlong(_ deletion: DeletionTime) throws {
        let p = try Self.aDeletesGammaAfterBsMerge("r6-transition-thisVersion-\(deletion)", previousVersionOnA: false, deletion, b: Self.addEpsilon)
        let who = "A on this version, delta at 10; B: epsilon at 11, merged at 11.5; A deletes gamma (\(deletion))"
        expectProbe(p.neither("gamma"), "\(who): gamma stays deleted on both Macs (\(Self.prompts(p)))")
        expectProbe(["alpha", "beta", "delta", "epsilon"].allSatisfy(p.both), "\(who): everything else on both Macs (\(p.report))")
    }

    /// B really edits gamma at 11 (with epsilon), A on 0.7.8 before: B's edit is kept against A's deletion (an edit is
    /// never lost to a removal), whichever is the newer.
    @Test(arguments: DeletionTime.allCases)
    func anEditTheOtherMacMadeIsKeptAgainstTheDeletion(_ deletion: DeletionTime) throws {
        let p = try Self.aDeletesGammaAfterBsMerge("r6-transition-edited-\(deletion)", previousVersionOnA: true, deletion) { c in
            c.customCommands.update("gamma") { $0.prompt = "edited again on B" }
            Self.addEpsilon(&c)
        }
        let who = "A on 0.7.8 took B's list, then delta at 10; B: gamma edited at 11; A deletes gamma (\(deletion))"
        expectProbe([p.a, p.b].allSatisfy { $0.command("gamma")?.prompt == "edited again on B" },
                    "\(who): B's edit of gamma on both Macs (\(Self.prompts(p)))")
        expectProbe(["alpha", "beta", "delta", "epsilon"].allSatisfy(p.both), "\(who): everything else on both Macs (\(p.report))")
    }

    /// A on 0.7.8 before deletes gamma and syncs at 10.5, before B's run: B's run at 11.5 merges its epsilon with A's
    /// list, and gamma stays deleted.
    @Test func aDeletionSyncedBeforeTheOtherMacsChangeHolds() throws {
        let p = try Self.aTookBsListAndAddedDelta("r6-transition-deletedFirst", previousVersionOnA: true)
        p.a.edit(at: pt(10.5)) { $0.customCommands.removeAll { $0.name == "gamma" } }
        p.a.sync(at: pt(10.5))
        p.b.edit(at: pt(11), Self.addEpsilon)
        p.b.sync(at: pt(11.5))
        p.settle(from: 13)
        let who = "A on 0.7.8 took B's list, then delta at 10, deleted gamma at 10.5 and synced; B: epsilon at 11, synced at 11.5"
        expectProbe(p.neither("gamma"), "\(who): gamma stays deleted on both Macs (\(Self.prompts(p)))")
        expectProbe(["alpha", "beta", "delta", "epsilon"].allSatisfy(p.both), "\(who): everything else on both Macs (\(p.report))")
    }
}
