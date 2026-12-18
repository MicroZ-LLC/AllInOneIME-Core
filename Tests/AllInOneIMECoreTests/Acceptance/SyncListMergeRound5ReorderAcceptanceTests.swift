import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 5 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 at c0e2a1d, finding "editing a command can erase a concurrent reorder".
// Written by an independent test author; the implementer may not edit them.
//
// Both Macs have [alpha, beta, gamma]. A edits beta's prompt; B moves beta to the front, the later of the two changes.
// `ICloudSync.listMerge` merges the two lists on the common copy `commonItems` gives: the record without the items either
// side changed since by its own time, so beta (A's edit) isn't in it. `ListChange.reordersOld` then compares only the
// items the common copy has (alpha, gamma), which neither Mac moved, finds no reorder, and keeps the older list's order:
// A's edit holds, B's reorder is gone, on both Macs. With the reorder the older change (it is then the list the merge
// starts from), both hold today.
//
// Decided (the review's words): the order is detected on the identities both Macs had in common (the record's); the
// items' times only decide which version of an item both changed wins.
//
// The rig is round 1's (`SyncedPair`) and round 3's (`ProbeMac.command`, `[CustomCommand].update`). Nothing here touches
// iCloud, the user's config or the network.

@Suite(.serialized)
struct SyncListMergeRound5ReorderAcceptanceTests {
    static let moved = ["beta", "alpha", "gamma"]

    static func moveBetaFirst(_ c: inout Config) {
        c.customCommands = moved.compactMap { name in c.customCommands.first { $0.name == name } }
    }

    static func editBeta(_ c: inout Config) {
        c.customCommands.update("beta") { $0.prompt = "edited on A" }
    }

    /// A edits beta at `editAt`, B moves beta first at `reorderAt`, neither syncing meanwhile; then A syncs and B after it
    /// (`editSyncsFirst`), or B and A after it; then both run a few times. Whether both changes hold on both Macs, and
    /// what each has.
    static func editAndReorder(_ name: String, editAt: Double, reorderAt: Double, editSyncsFirst: Bool) throws -> (held: Bool, report: String) {
        let p = SyncedPair(.commands, name)
        try #require(p.items(p.a) == ["alpha", "beta", "gamma"] && p.items(p.b) == ["alpha", "beta", "gamma"], "setup: \(p.report)")
        p.a.edit(at: pt(editAt), editBeta)
        p.b.edit(at: pt(reorderAt), moveBetaFirst)
        let last = max(editAt, reorderAt)
        if editSyncsFirst {
            p.a.sync(at: pt(last + 0.5))
            p.b.sync(at: pt(last + 1))
        } else {
            p.b.sync(at: pt(last + 0.5))
            p.a.sync(at: pt(last + 1))
        }
        p.settle(from: last + 2)
        let prompts = [p.a, p.b].map { "\($0.name): beta \($0.command("beta")?.prompt ?? "-")" }.joined(separator: ", ")
        let held = [p.a, p.b].allSatisfy { p.items($0) == moved && $0.command("beta")?.prompt == "edited on A" }
        return (held, "\(p.report); \(prompts)")
    }

    /// The review's case: A edits beta at 10, B moves beta first at 11. Today A's edit holds and B's order is gone, on
    /// both Macs, whichever syncs first.
    @Test(arguments: [true, false])
    func aReorderNewerThanAnEditOfTheCommandItMovesKeepsBoth(_ editSyncsFirst: Bool) throws {
        let (held, report) = try Self.editAndReorder("r5-reorderNewer-\(editSyncsFirst)", editAt: 10, reorderAt: 11, editSyncsFirst: editSyncsFirst)
        expectProbe(held, "A's edit of beta at 10, B's move of beta first at 11, \(editSyncsFirst ? "A" : "B") syncs first: "
                        + "\(Self.moved) with A's beta on both Macs (\(report))")
    }

    // MARK: - Must not change (passes today)

    /// The reorder the older change: B moves beta first at 10, A edits beta at 11. Both hold on both Macs.
    @Test(arguments: [true, false])
    func aReorderOlderThanAnEditOfTheCommandItMovesKeepsBoth(_ editSyncsFirst: Bool) throws {
        let (held, report) = try Self.editAndReorder("r5-reorderOlder-\(editSyncsFirst)", editAt: 11, reorderAt: 10, editSyncsFirst: editSyncsFirst)
        expectProbe(held, "B's move of beta first at 10, A's edit of beta at 11, \(editSyncsFirst ? "A" : "B") syncs first: "
                        + "\(Self.moved) with A's beta on both Macs (\(report))")
    }
}
