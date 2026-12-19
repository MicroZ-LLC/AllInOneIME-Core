import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync fix round (reproductions), pre-existing bug "S2": a Mac that turned sync off and
// on again (a rejoin: `Mode.rejoining`, `State.paused`) dated what it edited while off as the config file's last save
// (`ICloudSync.localEntry`, `changedAt` = `configChangeDate`: the turn-on's save), so an edit made long before won over
// a NEWER edit another Mac made meanwhile. The maintainer's rule: on a rejoin the lists merge item by item with each
// item's own edit time. A local item edited while off is as old as the edit; one untouched is as old as its record;
// per item the newer edit wins; a removal wins only over an edit older than it; nothing is lost silently.
//
// The app's controller runs the engine about 5 s after EVERY config change, also while sync is off (the run returns
// `.off` at once): `Rig.edit` does the same, so the file's date is the edit's and a run follows. Written by an
// independent test author; the implementer may not edit them. Nothing here touches iCloud, the user's config or the
// network.

/// Two Macs, A and B, that synced the custom commands alpha, beta, gamma both ways; A then turned sync off (at pt(8)).
struct RejoinRig {
    let p: SyncedPair
    var a: ProbeMac { p.a }
    var b: ProbeMac { p.b }

    /// The Mac's edit at `minute`, the controller's run 5 s after it (sync on or off).
    /// `sync` is only for the reader: B's runs are as the controller's, and A's while off return `.off`.
    static func edit(_ mac: ProbeMac, at minute: Double, _ change: (inout Config) -> Void) {
        mac.edit(at: pt(minute), change)
        mac.sync(at: pt(minute).addingTimeInterval(5))
    }

    init(_ name: String) throws {
        p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        Self.edit(p.a, at: 8) { $0.iCloudSync.enabled = false }
        try #require(p.a.state.paused.contains(.jargon), "setup: A's commands are paused: \(p.a.state.paused)")
    }

    /// A turns sync on again at `minute`, then both Macs run until they agree.
    func rejoin(at minute: Double) {
        Self.edit(a, at: minute) { $0.iCloudSync.enabled = true }
        p.settle(from: minute + 2)
    }

    static func prompt(_ name: String, _ mac: ProbeMac) -> String? { mac.config.customCommands.first { $0.name == name }?.prompt }
    func prompts(_ name: String) -> String { "A: \(Self.prompt(name, a) ?? "-"), B: \(Self.prompt(name, b) ?? "-")" }
    func bothHave(_ name: String, prompt: String) -> Bool { Self.prompt(name, a) == prompt && Self.prompt(name, b) == prompt }
    static func set(_ name: String, _ prompt: String) -> @Sendable (inout Config) -> Void { SyncListMergeItemAcceptanceTests.edit(name, prompt) }
}

@Suite(.serialized)
struct Quality079CoreSyncRejoinAcceptanceTests {
    // MARK: - Per item, the newer edit wins

    /// a. A edits beta at 10 while off; B edits it at 12 (newer); A turns sync on at 20. Today A's beta is dated 20, the
    /// turn-on's save (the config file's date), and beats B's 12: A's edit wins on both Macs.
    @Test func aNewerEditOnTheOtherMacBeatsAnEditMadeWhileOff() throws {
        let r = try RejoinRig("q079-rejoin-a")
        RejoinRig.edit(r.a, at: 10, RejoinRig.set("beta", "edited on A while off"))
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B later"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B later"), "B's newer edit of beta wins on both Macs (\(r.prompts("beta")))")
        expectProbe(r.p.both("alpha") && r.p.both("gamma"), "nothing else lost (\(r.p.report))")
    }

    /// b. The mirror: B edits beta at 10, A edits it while off at 12 (newer): A's edit wins on both Macs. (Passes today:
    /// A's edit is dated later than 12 in any case.)
    @Test func aNewerEditMadeWhileOffBeatsAnEditOnTheOtherMac() throws {
        let r = try RejoinRig("q079-rejoin-b")
        RejoinRig.edit(r.b, at: 10, RejoinRig.set("beta", "edited on B earlier"))
        RejoinRig.edit(r.a, at: 12, RejoinRig.set("beta", "edited on A while off"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on A while off"), "A's newer edit of beta wins on both Macs (\(r.prompts("beta")))")
    }

    /// c. A edits beta at 10 while off, then saves an unrelated setting at 14 (the file's date is 14); B edits beta at 12.
    /// A's edit is as old as when it was made (10), not as the file's last save (14, then 20): B's wins. Today A's beta is
    /// dated by the file's date and wins.
    @Test func anEditMadeWhileOffIsAsOldAsItWasMadeNotAsTheFilesLastSave() throws {
        let r = try RejoinRig("q079-rejoin-c")
        RejoinRig.edit(r.a, at: 10, RejoinRig.set("beta", "edited on A while off"))
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B between"))
        RejoinRig.edit(r.a, at: 14) { $0.maxTokens += 1 }
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B between"), "B's edit of beta (12) wins over A's (10), whatever A saved at 14 (\(r.prompts("beta")))")
    }

    /// d. A leaves beta alone while off; B edits it: B's edit is on both Macs, and A's other change (a new command) too.
    /// (Pins the rule: passes today.)
    @Test func anItemUntouchedWhileOffTakesTheOtherMacsEdit() throws {
        let r = try RejoinRig("q079-rejoin-d")
        RejoinRig.edit(r.a, at: 9) { $0.customCommands.append(probeCommand("delta")) }
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B"), "B's edit of the untouched beta is on both Macs (\(r.prompts("beta")))")
        expectProbe(r.p.both("delta"), "A's addition is kept (\(r.p.report))")
    }

    // MARK: - Removals

    /// e1. A removes beta at 10 while off; B edits it at 12 (newer): the removal wins only over an older edit, so beta
    /// stays, with B's edit, on both Macs.
    @Test func aRemovalMadeWhileOffLosesToANewerEditOnTheOtherMac() throws {
        let r = try RejoinRig("q079-rejoin-e1")
        RejoinRig.edit(r.a, at: 10) { $0.customCommands.removeAll { $0.name == "beta" } }
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B after the removal"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B after the removal"), "beta stays with B's newer edit (\(r.p.report); \(r.prompts("beta")))")
    }

    /// e2. B edits beta at 10; A removes it at 12 while off (newer): beta is gone on both Macs.
    @Test func aRemovalMadeWhileOffBeatsAnOlderEditOnTheOtherMac() throws {
        let r = try RejoinRig("q079-rejoin-e2")
        RejoinRig.edit(r.b, at: 10, RejoinRig.set("beta", "edited on B before the removal"))
        RejoinRig.edit(r.a, at: 12) { $0.customCommands.removeAll { $0.name == "beta" } }
        r.rejoin(at: 20)
        expectProbe(r.p.neither("beta"), "beta, removed after B's edit, is gone on both Macs (\(r.p.report))")
        expectProbe(r.p.both("alpha") && r.p.both("gamma"), "nothing else lost (\(r.p.report))")
    }

    // MARK: - Nothing lost

    /// f. Both Macs add a command while A is off: both stay on both Macs, with the rest. (Pins the rule: passes today.)
    @Test func additionsOnBothMacsWhileOneWasOffAreAllKept() throws {
        let r = try RejoinRig("q079-rejoin-f")
        RejoinRig.edit(r.a, at: 10) { $0.customCommands.append(probeCommand("delta")) }
        RejoinRig.edit(r.b, at: 12) { $0.customCommands.append(probeCommand("epsilon")) }
        r.rejoin(at: 20)
        expectProbe(r.p.both("delta") && r.p.both("epsilon"), "both additions on both Macs (\(r.p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "nothing else lost (\(r.p.report))")
    }
}
