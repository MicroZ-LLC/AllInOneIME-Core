import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct RejoinRig {
    let p: SyncedPair
    var a: ProbeMac { p.a }
    var b: ProbeMac { p.b }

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

    @Test func aNewerEditOnTheOtherMacBeatsAnEditMadeWhileOff() throws {
        let r = try RejoinRig("q079-rejoin-a")
        RejoinRig.edit(r.a, at: 10, RejoinRig.set("beta", "edited on A while off"))
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B later"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B later"), "B's newer edit of beta wins on both Macs (\(r.prompts("beta")))")
        expectProbe(r.p.both("alpha") && r.p.both("gamma"), "nothing else lost (\(r.p.report))")
    }

    @Test func aNewerEditMadeWhileOffBeatsAnEditOnTheOtherMac() throws {
        let r = try RejoinRig("q079-rejoin-b")
        RejoinRig.edit(r.b, at: 10, RejoinRig.set("beta", "edited on B earlier"))
        RejoinRig.edit(r.a, at: 12, RejoinRig.set("beta", "edited on A while off"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on A while off"), "A's newer edit of beta wins on both Macs (\(r.prompts("beta")))")
    }

    @Test func anEditMadeWhileOffIsAsOldAsItWasMadeNotAsTheFilesLastSave() throws {
        let r = try RejoinRig("q079-rejoin-c")
        RejoinRig.edit(r.a, at: 10, RejoinRig.set("beta", "edited on A while off"))
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B between"))
        RejoinRig.edit(r.a, at: 14) { $0.maxTokens += 1 }
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B between"), "B's edit of beta (12) wins over A's (10), whatever A saved at 14 (\(r.prompts("beta")))")
    }

    @Test func anItemUntouchedWhileOffTakesTheOtherMacsEdit() throws {
        let r = try RejoinRig("q079-rejoin-d")
        RejoinRig.edit(r.a, at: 9) { $0.customCommands.append(probeCommand("delta")) }
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B"), "B's edit of the untouched beta is on both Macs (\(r.prompts("beta")))")
        expectProbe(r.p.both("delta"), "A's addition is kept (\(r.p.report))")
    }

    @Test func aRemovalMadeWhileOffLosesToANewerEditOnTheOtherMac() throws {
        let r = try RejoinRig("q079-rejoin-e1")
        RejoinRig.edit(r.a, at: 10) { $0.customCommands.removeAll { $0.name == "beta" } }
        RejoinRig.edit(r.b, at: 12, RejoinRig.set("beta", "edited on B after the removal"))
        r.rejoin(at: 20)
        expectProbe(r.bothHave("beta", prompt: "edited on B after the removal"), "beta stays with B's newer edit (\(r.p.report); \(r.prompts("beta")))")
    }

    @Test func aRemovalMadeWhileOffBeatsAnOlderEditOnTheOtherMac() throws {
        let r = try RejoinRig("q079-rejoin-e2")
        RejoinRig.edit(r.b, at: 10, RejoinRig.set("beta", "edited on B before the removal"))
        RejoinRig.edit(r.a, at: 12) { $0.customCommands.removeAll { $0.name == "beta" } }
        r.rejoin(at: 20)
        expectProbe(r.p.neither("beta"), "beta, removed after B's edit, is gone on both Macs (\(r.p.report))")
        expectProbe(r.p.both("alpha") && r.p.both("gamma"), "nothing else lost (\(r.p.report))")
    }

    @Test func additionsOnBothMacsWhileOneWasOffAreAllKept() throws {
        let r = try RejoinRig("q079-rejoin-f")
        RejoinRig.edit(r.a, at: 10) { $0.customCommands.append(probeCommand("delta")) }
        RejoinRig.edit(r.b, at: 12) { $0.customCommands.append(probeCommand("epsilon")) }
        r.rejoin(at: 20)
        expectProbe(r.p.both("delta") && r.p.both("epsilon"), "both additions on both Macs (\(r.p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "nothing else lost (\(r.p.report))")
    }
}
