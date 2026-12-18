import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3 of plan row 7 (a synced list keeps what each Mac added or removed), from the third
// independent review of MicroZ-LLC/AllInOneIME-Core#11 (at 575078b), finding 3. Written by an independent test author;
// the implementer may not edit them.
//
// Finding 3, "a merge timestamp can make an older command edit beat a newer one". A list changed on both Macs is merged
// item by item (`ICloudSync.listMerge`): the older list with the newer list's difference applied, so on an item both
// changed the version from the list with the newer STAMP wins. But a list's stamp is when the list last changed, not
// when that item did: a merge is stamped when it is made (after both), and a Mac's upload when its last change of any
// item was made. A Mac that edited an item at 12 loses it to another Mac's edit of the same item made at 11, carried in
// a list stamped 13 (merged then, or changed in another item then).
//
// Decided: a same-item conflict is decided by when each ITEM was last changed. The design the implementer was given:
// per-item times kept in the sync's own records (iCloud's settings.json entry and this Mac's state.json; never the
// user's config.json, whose format doesn't change); an item with no time of its own (a record from an older version)
// is as old as its list's stamp (today's rule). These tests go through behaviour; only an older version's records are
// written by hand, in the format that version writes (no field this round adds).
//
// The rig is round 1's (`SyncedPair`) and round 2's (`EditableItem`: an item edited without changing its identity, a
// command's prompt, a hidden word's or an English word's case; `SyncedPair.third`, `settle(_:from:)`).

extension SyncedPair {
    /// The file iCloud holds the entries in.
    var settingsURL: URL { drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)") }

    /// The fields an entry has in the previous version's files (`ICloudSync.Entry.json`), and those of its record.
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

    /// The synced keys' entries as the previous version writes them: nothing else.
    static func previousEntries(_ entries: [String: AIConfig.JSONValue]) -> [String: AIConfig.JSONValue] {
        var out: [String: AIConfig.JSONValue] = [:]
        for (key, entry) in entries where ICloudSync.category(of: key) != nil {
            guard case let .object(fields) = entry else { continue }
            out[key] = .object(fields.filter { previousEntryFields.contains($0.key) })
        }
        return out
    }

    /// Both Macs' records and iCloud's settings.json as the previous version left them (the Macs upgraded right now):
    /// only what that version writes.
    func asThePreviousVersionLeftThem() throws {
        for mac in [a, b] {
            var state = try Self.object(at: mac.engine.stateURL).filter { Self.previousStateFields.contains($0.key) }
            if case let .object(entries)? = state["entries"] { state["entries"] = .object(Self.previousEntries(entries)) }
            try Self.write(state, to: mac.engine.stateURL)
        }
        try Self.write(Self.previousEntries(try Self.object(at: settingsURL)), to: settingsURL)
    }

    /// A Mac of the previous version edits command `name`'s prompt on top of iCloud's list and puts it up at `at`: it
    /// writes the custom commands' entry as that version does, every other entry of settings.json as it is.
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

/// Which Mac edits the item last, and which syncs first.
struct EditOrder: Sendable, CustomTestStringConvertible {
    let aEditsLast: Bool, aSyncsFirst: Bool

    var testDescription: String { "\(aEditsLast ? "A" : "B") edits last, \(aSyncsFirst ? "A" : "B") syncs first" }

    static let all = [true, false].flatMap { last in [true, false].map { EditOrder(aEditsLast: last, aSyncsFirst: $0) } }
}

@Suite(.serialized)
struct SyncListMergeRound3ItemTimesAcceptanceTests {
    typealias Edit = SyncListMergeItemAcceptanceTests

    /// The item's two versions: the older edit's and the newer's (a hidden word's or an English word's case).
    static func edits(of item: EditableItem) -> (older: String, newer: String) {
        item.list.key == ICloudSync.commandsKey ? ("the older edit", "the newer edit") : (item.saved, item.theirs)
    }

    static func versions(of item: EditableItem, _ mac: ProbeMac...) -> String {
        mac.map { "\($0.name): \(item.read($0.config, item.name) ?? "-")" }.joined(separator: ", ")
    }

    /// The review's case: the first Mac adds an unrelated item (X) and syncs at 10; the other edits the item at 11; the
    /// first edits the same item at 12; the other syncs at 13 (its merge stamped 13); the first syncs at 14. Today the
    /// first Mac's newer edit (12) loses to the merge's (11, stamped 13), on both Macs. Either Mac first.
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

    /// The other Mac's list is stamped after the edit here because it changed ANOTHER item since its own edit of this
    /// one: B edits the item at 11 and syncs; A edits it at 12; B adds Y at 12.5 and syncs; A syncs. Today B's list's
    /// stamp (12.5) decides, and A's newer edit is lost on both Macs.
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

    /// Three Macs: B edits `alpha` at 11 and syncs; A edits it at 12; C, which never touched it, adds `delta` at 12.5 and
    /// syncs at 13 (merging B's edit: its list stamped 13); A syncs at 14. Today A's newer edit loses to B's, carried in
    /// C's merge, on every Mac.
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

    /// Right after an upgrade (both Macs' records and iCloud's settings.json as the previous version left them: no item's
    /// time anywhere), the review's case still takes the newer edit: each edit's time is known from the run that finds it.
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

    // MARK: - Must not change (pass today)

    /// Two edits of the same item, nothing else changed: the newer wins on both Macs, whichever Mac edits last and
    /// whichever syncs first.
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

    /// The Mac that merges made the newer edit itself: A adds `delta` and syncs at 10, edits `alpha` at 11; B edits
    /// `alpha` at 12 and merges at 13; A syncs. B's edit wins on both Macs.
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

    /// An edit put up by a Mac of the previous version (its entry has no item's time) against one made here at 12: its
    /// edit is as old as its entry's stamp, so it wins when stamped 13 and loses when stamped 11.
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

    /// Three Macs each change the list (A adds `delta`, B edits `alpha`, C deletes `beta`), then run in turn: after two
    /// rounds every Mac has every change, in the same order.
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
