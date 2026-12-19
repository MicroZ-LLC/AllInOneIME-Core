import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync fix round, second loop (reproductions): the independent reviewer's findings on
// the fixes of the first loop. A, C: an upload another Mac's write overwrote (`ICloudSync+Overlap.swift`) is lost again
// after one more edit on top of the overwriting entry, or after a rejoin. B: an edit made while only the jargon CATEGORY
// was switched off is dated by the switch-on's save. D (Quality079CoreSyncReviewJargonAcceptanceTests): a jargon file
// deleted during a run fails the run. Written by an independent test author; the implementer may not edit them.
//
// The rig is `Quality079CoreSyncOverlapAcceptanceTests`' (`SyncedPair`, a copy of the iCloud folder put back to emulate
// two runs that both read settings.json before either wrote it) and `RejoinRig`'s (a run 5 s after every config change,
// as the app's controller does). Nothing here touches iCloud, the user's config or the network.

/// Two Macs (and a third, C, when asked) that synced alpha, beta, gamma, and then the race: A's delta (10) is overwritten
/// by B's epsilon (10.5), both having read the folder before either wrote.
struct OverwrittenUpload {
    let p: SyncedPair
    let c: ProbeMac?

    init(_ name: String, third: Bool = false) throws {
        p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        if third {
            let mac = ProbeMac("\(name)-C", in: p.world, drive: p.drive) { _ in }
            mac.sync(at: pt(6.5)); p.a.sync(at: pt(6.6)); p.b.sync(at: pt(6.7)); mac.sync(at: pt(6.8))
            try #require(["alpha", "beta", "gamma"].allSatisfy { mac.commands.contains($0) }, "setup: C joined (\(mac.commands))")
            c = mac
        } else {
            c = nil
        }
        let fm = FileManager.default
        let folder = p.drive.appendingPathComponent("AllInOneIME")
        let copy = p.world.root.appendingPathComponent("folder-before")
        try fm.copyItem(at: folder, to: copy)
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.edit(at: pt(10.5)) { $0.customCommands.append(probeCommand("epsilon")) }
        let aRun = p.a.sync(at: pt(11))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its list up (\(aRun.uploaded))")
        try fm.removeItem(at: folder)
        try fm.copyItem(at: copy, to: folder)  // the folder as B's run read it, before A's write landed
        let bRun = p.b.sync(at: pt(11.5))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        let text = Self.settingsText(p)
        try #require(text.contains("epsilon") && !text.contains("delta"), "setup: B's write replaced A's, as in the race")
    }

    static func settingsText(_ p: SyncedPair) -> String { Quality079CoreSyncOverlapAcceptanceTests.settingsText(p) }

    /// Every command that was added, on both (or all three) Macs and in settings.json.
    func expectAllKept(_ names: [String], after what: String) {
        let text = Self.settingsText(p)
        for name in names {
            expectProbe(p.both(name) && c?.commands.contains(name) != false, "\(name) on every Mac \(what) (\(report))")
            expectProbe(text.contains(name), "\(name) in settings.json \(what)")
        }
    }

    var report: String { p.report + (c.map { ", C: \($0.commands)" } ?? "") }
}

@Suite(.serialized)
struct Quality079CoreSyncReviewAcceptanceTests {
    // MARK: - A. The overwritten upload, after one more edit on top of the overwriting entry

    /// A's delta (10) is overwritten by B's epsilon (10.5). Before A runs again B adds zeta and syncs: B's new entry
    /// is made on top of its own epsilon entry, whose `seen` (10.5) is not older than A's upload (10), so A takes it for
    /// "made on top of my upload" (`overwritten` is false: `seen` is only the latest date of the entry's history). Then
    /// A, B, A, B. Expected: delta, epsilon, zeta everywhere. Today delta is gone on both Macs and from settings.json.
    @Test func anOverwrittenUploadSurvivesOneMoreEditOnTopOfTheOverwritingEntry() throws {
        let r = try OverwrittenUpload("q079-review-a")
        r.p.b.edit(at: pt(11.7)) { $0.customCommands.append(probeCommand("zeta")) }
        r.p.b.sync(at: pt(11.7))
        r.p.a.sync(at: pt(12)); r.p.b.sync(at: pt(13)); r.p.a.sync(at: pt(14)); r.p.b.sync(at: pt(15))
        r.expectAllKept(["delta", "epsilon", "zeta"], after: "A, B, A, B")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same commands on both Macs (\(r.report))")
    }

    /// The same, the edit on top of B's entry made by a third Mac C (it took B's list at 11.6, added zeta at 11.7).
    @Test func anOverwrittenUploadSurvivesAThirdMacsEditOnTopOfTheOverwritingEntry() throws {
        let r = try OverwrittenUpload("q079-review-a3", third: true)
        let c = try #require(r.c)
        c.sync(at: pt(11.6))
        c.edit(at: pt(11.7)) { $0.customCommands.append(probeCommand("zeta")) }
        c.sync(at: pt(11.7))
        for round in 0..<2 {
            let t = 12 + Double(3 * round)
            r.p.a.sync(at: pt(t)); r.p.b.sync(at: pt(t + 1)); c.sync(at: pt(t + 2))
        }
        r.expectAllKept(["delta", "epsilon", "zeta"], after: "A, B, C, A, B, C")
    }

    // MARK: - C. The overlap marker, across a rejoin

    /// A's delta is overwritten (as above); A turns sync off before its next run (the run returns `.off`) and on again
    /// later. A marker counts as settled outside normal mode (`settleUploads`: `known[marker] = nil` whatever the mode),
    /// so the rejoin never finds out that delta is not in iCloud. Expected: delta back on both Macs and in settings.json.
    @Test func anOverwrittenUploadComesBackAfterTheMacTurnedSyncOffAndOn() throws {
        let r = try OverwrittenUpload("q079-review-c")
        RejoinRig.edit(r.p.a, at: 12) { $0.iCloudSync.enabled = false }
        RejoinRig.edit(r.p.a, at: 20) { $0.iCloudSync.enabled = true }
        r.p.settle(from: 22)
        r.expectAllKept(["delta", "epsilon"], after: "a rejoin")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "nothing else lost (\(r.report))")
    }
}

/// B. A category's own switch turned off and on (not sync as a whole): `state.pending = plan.pending` clears what a
/// run noted, and only `off()` and `unavailable()` note the pending item times, so an edit made while the category was
/// off is dated by the config save that turned it on.
@Suite(.serialized)
struct Quality079CoreSyncReviewCategoryAcceptanceTests {
    /// Two Macs that synced the commands; A turned the jargon category off at 8 (the run 5 s later).
    private func rig(_ name: String) throws -> SyncedPair {
        try #require(ICloudSync.category(of: ICloudSync.commandsKey) == .jargon, "setup: the commands are in the jargon category")
        let p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        RejoinRig.edit(p.a, at: 8) { $0.iCloudSync.jargon = false }
        try #require(p.a.state.paused.contains(.jargon), "setup: A's commands are paused: \(p.a.state.paused)")
        return p
    }

    private func prompts(_ p: SyncedPair) -> String { "A: \(RejoinRig.prompt("beta", p.a) ?? "-"), B: \(RejoinRig.prompt("beta", p.b) ?? "-")" }

    /// A edits beta at 10 with the category off; B edits it at 12 (newer); A turns the category on at 20. Expected: B's
    /// edit on both Macs. Today A's edit is dated by the save at 20 and wins.
    @Test func anEditMadeWhileACategoryWasOffIsAsOldAsItIs() throws {
        let p = try rig("q079-review-b1")
        RejoinRig.edit(p.a, at: 10, RejoinRig.set("beta", "edited on A while off"))
        RejoinRig.edit(p.b, at: 12, RejoinRig.set("beta", "edited on B later"))
        RejoinRig.edit(p.a, at: 20) { $0.iCloudSync.jargon = true }
        p.settle(from: 22)
        let (a, b) = (RejoinRig.prompt("beta", p.a), RejoinRig.prompt("beta", p.b))
        expectProbe(a == "edited on B later" && b == "edited on B later", "B's newer edit of beta (12) on both Macs (\(prompts(p)))")
    }

    /// B edits beta at 10; A removes it at 12 while the category is off; A turns it on at 20. Expected: beta gone on
    /// both Macs (the removal is newer than the edit).
    @Test func aRemovalMadeWhileACategoryWasOffBeatsAnOlderEdit() throws {
        let p = try rig("q079-review-b2")
        RejoinRig.edit(p.b, at: 10, RejoinRig.set("beta", "edited on B before the removal"))
        RejoinRig.edit(p.a, at: 12) { $0.customCommands.removeAll { $0.name == "beta" } }
        RejoinRig.edit(p.a, at: 20) { $0.iCloudSync.jargon = true }
        p.settle(from: 22)
        expectProbe(p.neither("beta"), "beta, removed (12) after B's edit (10), is gone on both Macs (\(p.report))")
        expectProbe(p.both("alpha") && p.both("gamma"), "nothing else lost (\(p.report))")
    }
}
