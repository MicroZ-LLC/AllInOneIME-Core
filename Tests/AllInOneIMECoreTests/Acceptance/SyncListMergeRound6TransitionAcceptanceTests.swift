import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension SyncedPair {
    func asThePreviousVersionLeftTheRecord(of mac: ProbeMac) throws {
        var state = try Self.object(at: mac.engine.stateURL).filter { Self.previousStateFields.contains($0.key) }
        if case let .object(entries)? = state["entries"] { state["entries"] = .object(Self.previousEntries(entries)) }
        try Self.write(state, to: mac.engine.stateURL)
    }
}

enum DeletionTime: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case afterTheOtherMacsMerge
    case beforeTheOtherMacsMerge

    var testDescription: String { rawValue }

    var at: Double { self == .afterTheOtherMacsMerge ? 12 : 11.2 }
}

@Suite(.serialized)
struct SyncListMergeRound6TransitionAcceptanceTests {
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

    @Test(arguments: DeletionTime.allCases)
    func aDeletionHoldsAgainstAnItemsTimeTheOtherMacCarriedOverThisMacsUnknownOne(_ deletion: DeletionTime) throws {
        let p = try Self.aDeletesGammaAfterBsMerge("r6-transition-\(deletion)", previousVersionOnA: true, deletion, b: Self.addEpsilon)
        let who = "A on 0.7.8 took B's list, then delta at 10; B: epsilon at 11, merged at 11.5; A deletes gamma (\(deletion))"
        expectProbe(p.neither("gamma"), "\(who): gamma stays deleted on both Macs (\(Self.prompts(p)))")
        expectProbe(["alpha", "beta", "delta", "epsilon"].allSatisfy(p.both), "\(who): everything else on both Macs (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "\(who): the same list on both Macs (\(p.report))")
    }

    @Test(arguments: DeletionTime.allCases)
    func aDeletionHoldsWhenThisMacWasOnThisVersionAllAlong(_ deletion: DeletionTime) throws {
        let p = try Self.aDeletesGammaAfterBsMerge("r6-transition-thisVersion-\(deletion)", previousVersionOnA: false, deletion, b: Self.addEpsilon)
        let who = "A on this version, delta at 10; B: epsilon at 11, merged at 11.5; A deletes gamma (\(deletion))"
        expectProbe(p.neither("gamma"), "\(who): gamma stays deleted on both Macs (\(Self.prompts(p)))")
        expectProbe(["alpha", "beta", "delta", "epsilon"].allSatisfy(p.both), "\(who): everything else on both Macs (\(p.report))")
    }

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
