import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension SyncedPair {
    var settingsURL: URL { drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)") }

    static let previousEntryFields: Set<String> = ["value", "deleted", "modified", "by", "base"]
    static let previousStateFields: Set<String> = ["macID", "machine", "entries", "lastSync", "lastError", "setAside", "joined",
                                                   "paused", "ownConfigWrite", "questionsSeen", "questionsCleared",
                                                   "pendingRemovals", "rejected"]

    static func object(at url: URL) throws -> [String: AIConfig.JSONValue] {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        guard case let .object(fields)? = AIConfig.JSONValue(json) else { throw CocoaError(.fileReadCorruptFile) }
        return fields
    }

    static func write(_ fields: [String: AIConfig.JSONValue], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(AIConfig.JSONValue.object(fields)).write(to: url, options: .atomic)
    }

    static func previousEntries(_ entries: [String: AIConfig.JSONValue]) -> [String: AIConfig.JSONValue] {
        var out: [String: AIConfig.JSONValue] = [:]
        for (key, entry) in entries where ICloudSync.category(of: key) != nil {
            guard case let .object(fields) = entry else { continue }
            out[key] = .object(fields.filter { previousEntryFields.contains($0.key) })
        }
        return out
    }

    func asThePreviousVersionLeftThem() throws {
        for mac in [a, b] {
            var state = try Self.object(at: mac.engine.stateURL).filter { Self.previousStateFields.contains($0.key) }
            if case let .object(entries)? = state["entries"] { state["entries"] = .object(Self.previousEntries(entries)) }
            try Self.write(state, to: mac.engine.stateURL)
        }
        try Self.write(Self.previousEntries(try Self.object(at: settingsURL)), to: settingsURL)
    }

    func previousVersionMac(edits name: String, to prompt: String, at: Date) throws {
        var file = try Self.object(at: settingsURL)
        guard case let .object(entry)? = file[ICloudSync.commandsKey], case let .array(commands)? = entry["value"] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let edited: [AIConfig.JSONValue] = commands.map { command in
            guard case var .object(fields) = command, fields["name"] == .string(name) else { return command }
            fields["prompt"] = .string(prompt)
            return .object(fields)
        }
        let base = entry["base"] ?? .object(["modified": entry["modified"] ?? .null, "by": entry["by"] ?? .null])
        file[ICloudSync.commandsKey] = .object(["value": .array(edited), "modified": .string(ICloudSync.dateText(at)),
                                                "by": .string("previous-version-mac"), "base": base])
        try Self.write(file, to: settingsURL)
    }
}

struct EditOrder: Sendable, CustomTestStringConvertible {
    let aEditsLast: Bool, aSyncsFirst: Bool

    var testDescription: String { "\(aEditsLast ? "A" : "B") edits last, \(aSyncsFirst ? "A" : "B") syncs first" }

    static let all = [true, false].flatMap { last in [true, false].map { EditOrder(aEditsLast: last, aSyncsFirst: $0) } }
}

@Suite(.serialized)
struct SyncListMergeRound3ItemTimesAcceptanceTests {
    typealias Edit = SyncListMergeItemAcceptanceTests

    static func edits(of item: EditableItem) -> (older: String, newer: String) {
        item.list.key == ICloudSync.commandsKey ? ("the older edit", "the newer edit") : (item.saved, item.theirs)
    }

    static func versions(of item: EditableItem, _ mac: ProbeMac...) -> String {
        mac.map { "\($0.name): \(item.read($0.config, item.name) ?? "-")" }.joined(separator: ", ")
    }

    @Test(arguments: EditableItem.all, [true, false])
    func aNewerEditOfAnItemWinsOverAnOlderOneInAListMergedLater(_ item: EditableItem, _ aIsFirst: Bool) throws {
        let p = SyncedPair(item.list, "r3-times-\(aIsFirst)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (first, other) = aIsFirst ? (p.a, p.b) : (p.b, p.a)
        let (older, newer) = Self.edits(of: item)
        first.edit(at: pt(10)) { item.list.add(&$0, item.list.x) }
        first.sync(at: pt(10))
        other.edit(at: pt(11)) { item.set(&$0, item.name, older) }
        first.edit(at: pt(12)) { item.set(&$0, item.name, newer) }
        other.sync(at: pt(13))
        first.sync(at: pt(14))
        p.settle(other, first, from: 15)
        let who = "\(item.list.key), \(first.name) edits last"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): the newer edit (\(newer)) on both Macs (\(Self.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(who): \(item.list.x) kept (\(p.report))")
    }

    @Test(arguments: EditableItem.all)
    func aNewerEditOfAnItemWinsOverAnOlderOneWhoseListChangedAnotherItemSince(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r3-timesOther")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Self.edits(of: item)
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, older) }
        p.b.sync(at: pt(11))
        p.a.edit(at: pt(12)) { item.set(&$0, item.name, newer) }
        p.b.edit(at: pt(12.5)) { item.list.add(&$0, item.list.y) }
        p.b.sync(at: pt(12.5))
        p.a.sync(at: pt(14))
        p.settle(from: 15)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key): A's edit at 12 over B's at 11 (\(Self.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.y), "\(item.list.key): B's \(item.list.y) kept (\(p.report))")
    }

    @Test func aNewerEditOfAnItemWinsOverAnOlderOneCarriedThroughAThirdMacsMerge() throws {
        let p = SyncedPair(.commands, "r3-times3")
        let c = p.third("r3-times3-C")
        c.sync(at: pt(7)); p.a.sync(at: pt(8)); p.b.sync(at: pt(9))
        try #require(p.ready && p.items(c) == p.items(p.a), "setup: \(p.report([p.a, p.b, c]))")
        p.b.edit(at: pt(11), Edit.edit("alpha", "edited on B"))
        p.b.sync(at: pt(11))
        p.a.edit(at: pt(12), Edit.edit("alpha", "edited on A"))
        c.edit(at: pt(12.5)) { $0.customCommands.append(probeCommand("delta")) }
        c.sync(at: pt(13))
        p.a.sync(at: pt(14))
        p.settle([p.a, p.b, c], from: 15)
        let prompts = [p.a, p.b, c].map { "\($0.name): \($0.command("alpha")?.prompt ?? "-")" }
        expectProbe([p.a, p.b, c].allSatisfy { $0.command("alpha")?.prompt == "edited on A" }, "A's edit at 12 everywhere (\(prompts))")
        expectProbe(p.all([p.a, p.b, c], have: "delta"), "C's delta kept (\(p.report([p.a, p.b, c])))")
    }

    @Test func rightAfterAnUpgradeANewerEditOfAnItemStillWins() throws {
        let p = SyncedPair(.commands, "r3-upgrade")
        try #require(p.ready, "setup: \(p.report)")
        try p.asThePreviousVersionLeftThem()
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11), Edit.edit("alpha", "edited on B"))
        p.a.edit(at: pt(12), Edit.edit("alpha", "edited on A"))
        p.b.sync(at: pt(13))
        p.a.sync(at: pt(14))
        p.settle(from: 15)
        let prompts = "A: \(p.a.command("alpha")?.prompt ?? "-"), B: \(p.b.command("alpha")?.prompt ?? "-")"
        expectProbe(p.a.command("alpha")?.prompt == "edited on A" && p.b.command("alpha")?.prompt == "edited on A",
                    "A's edit at 12 on both Macs (\(prompts))")
        expectProbe(p.both("delta"), "delta kept (\(p.report))")
    }

    @Test(arguments: EditableItem.all, EditOrder.all)
    func theNewerOfTwoEditsOfAnItemWinsInEitherSyncOrder(_ item: EditableItem, _ order: EditOrder) throws {
        let (aEditsLast, aSyncsFirst) = (order.aEditsLast, order.aSyncsFirst)
        let p = SyncedPair(item.list, "r3-twoEdits-\(order.testDescription)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Self.edits(of: item)
        p.a.edit(at: pt(aEditsLast ? 12 : 11)) { item.set(&$0, item.name, aEditsLast ? newer : older) }
        p.b.edit(at: pt(aEditsLast ? 11 : 12)) { item.set(&$0, item.name, aEditsLast ? older : newer) }
        let (one, two) = aSyncsFirst ? (p.a, p.b) : (p.b, p.a)
        one.sync(at: pt(13))
        two.sync(at: pt(14))
        p.settle(one, two, from: 15)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key): \(newer) on both (\(Self.versions(of: item, p.a, p.b)))")
    }

    @Test func theMergingMacsOwnNewerEditWins() throws {
        let p = SyncedPair(.commands, "r3-mergerNewer")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.a.sync(at: pt(10))
        p.a.edit(at: pt(11), Edit.edit("alpha", "edited on A"))
        p.b.edit(at: pt(12), Edit.edit("alpha", "edited on B"))
        p.b.sync(at: pt(13))
        p.a.sync(at: pt(14))
        p.settle(from: 15)
        let prompts = "A: \(p.a.command("alpha")?.prompt ?? "-"), B: \(p.b.command("alpha")?.prompt ?? "-")"
        expectProbe(p.a.command("alpha")?.prompt == "edited on B" && p.b.command("alpha")?.prompt == "edited on B", prompts)
        expectProbe(p.both("delta"), "delta kept (\(p.report))")
    }

    @Test(arguments: [true, false])
    func anEditFromAMacOfThePreviousVersionWinsWhenNewerAndLosesWhenOlder(_ itsEditIsNewer: Bool) throws {
        let p = SyncedPair(.commands, "r3-previous-\(itsEditIsNewer)")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(12), Edit.edit("alpha", "edited on A"))
        try p.previousVersionMac(edits: "alpha", to: "edited on the previous version", at: pt(itsEditIsNewer ? 13 : 11))
        p.a.sync(at: pt(14))
        p.settle(from: 15)
        let newer = itsEditIsNewer ? "edited on the previous version" : "edited on A"
        let prompts = "A: \(p.a.command("alpha")?.prompt ?? "-"), B: \(p.b.command("alpha")?.prompt ?? "-")"
        expectProbe(p.a.command("alpha")?.prompt == newer && p.b.command("alpha")?.prompt == newer, "want \(newer): \(prompts)")
    }

    @Test func threeMacsConvergeAfterTwoRounds() throws {
        let p = SyncedPair(.commands, "r3-three")
        let c = p.third("r3-three-C")
        c.sync(at: pt(7)); p.a.sync(at: pt(8)); p.b.sync(at: pt(9))
        try #require(p.ready && p.items(c) == p.items(p.a), "setup: \(p.report([p.a, p.b, c]))")
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.edit(at: pt(11), Edit.edit("alpha", "edited on B"))
        c.edit(at: pt(12)) { $0.customCommands.removeAll { $0.name == "beta" } }
        for (i, mac) in [p.a, p.b, c, p.a, p.b, c].enumerated() { mac.sync(at: pt(13 + Double(i))) }
        let macs = [p.a, p.b, c]
        expectProbe(macs.allSatisfy { p.items($0) == p.items(p.a) }, "the same list everywhere (\(p.report(macs)))")
        expectProbe(Set(p.items(p.a)) == ["alpha", "gamma", "delta"], "every change kept (\(p.report(macs)))")
        expectProbe(macs.allSatisfy { $0.command("alpha")?.prompt == "edited on B" }, "B's edit everywhere")
    }
}
