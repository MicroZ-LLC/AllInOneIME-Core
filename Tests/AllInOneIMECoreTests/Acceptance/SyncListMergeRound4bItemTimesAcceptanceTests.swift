import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum ListPutUp: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case thisVersion
    case rejoin
    case previousVersion
    case previousVersionOnA
    case afterICloudLostIt

    var testDescription: String { rawValue }

    static let withoutItemTimes: [ListPutUp] = [.previousVersion, .previousVersionOnA, .afterICloudLostIt]
    static let withItemTimes: [ListPutUp] = [.thisVersion, .rejoin]
}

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

    func asThePreviousVersionLeftThem(onlyOn mac: ProbeMac) throws {
        var state = try Self.object(at: mac.engine.stateURL).filter { Self.previousStateFields.contains($0.key) }
        if case let .object(entries)? = state["entries"] { state["entries"] = .object(Self.previousEntries(entries)) }
        try Self.write(state, to: mac.engine.stateURL)
        try Self.write(Self.previousEntries(try Self.object(at: settingsURL)), to: settingsURL)
    }

    var prompts: String {
        [a, b].map { "\($0.name): \(items($0)), alpha \($0.command("alpha")?.prompt ?? "-"), gamma \($0.command("gamma")?.prompt ?? "-")" }
            .joined(separator: "; ")
    }
}

extension EditableItem {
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

    @Test(arguments: ListPutUp.withItemTimes, OfflineListChange.allCases)
    func aChangeMadeOfflineHoldsAgainstAChangeOnTopOfAnEntryWithItemTimes(_ how: ListPutUp, _ change: OfflineListChange) throws {
        let p = try Self.offlineChangeMeetsAChangeOnTop(of: how, change)
        let who = "B: \(change) at 8, offline; A: delta at 10 (\(how)), alpha edited at 12"
        p.settle(from: 14)
        expectProbe(change.held(on: p.a) && change.held(on: p.b), "\(who): B's change on both Macs (\(p.prompts))")
        expectProbe([p.a, p.b].allSatisfy { $0.command("alpha")?.prompt == "edited on A" } && p.both("delta"),
                    "\(who): A's alpha and delta on both Macs (\(p.prompts))")
    }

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
