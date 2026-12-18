import Foundation
import Testing
@testable import AllInOneIMECore

/// `ICloudSync.listMerged`'s edges the acceptance tests (SyncListMergeAcceptanceTests) don't reach: values that aren't
/// lists, duplicates, items with no identity, long lists, and a merge that settles; and a run's record of a list of
/// iCloud's refused on its own, merged while Settings saved.
struct ICloudSyncListMergeTests {
    typealias J = AIConfig.JSONValue
    static func words(_ items: [String]) -> J { .array(items.map { .string($0) }) }
    static func merged(_ file: [String], _ old: [String], _ new: [String], key: String = ICloudSync.removedCandidatesKey) -> [String]? {
        ICloudSync.listMerged(file: words(file), old: words(old), new: words(new), key: key)?.strings
    }

    @Test("a value that isn't a list, or a key that isn't a synced list: nil (the caller takes it whole, as before)")
    func notAList() {
        #expect(ICloudSync.listMerged(file: .string("x"), old: Self.words(["a"]), new: Self.words(["a", "b"]), key: "fuzzyPinyin") == nil)
        #expect(ICloudSync.listMerged(file: nil, old: Self.words(["a"]), new: Self.words(["a", "b"]), key: "fuzzyPinyin") == nil)
        #expect(Self.merged(["a"], ["a"], ["a", "b"], key: "keyboardLayouts") == nil)
    }

    @Test("an item twice in the file stays (no item neither side removed is dropped); one removed goes every time")
    func duplicates() {
        #expect(Self.merged(["a", "b", "a"], ["a", "b"], ["a", "b", "c"]) == ["a", "b", "c", "a"])  // c after b, as in `new`
        #expect(Self.merged(["a", "b", "a", "x"], ["a", "b"], ["b"]) == ["b", "x"])
        #expect(Self.merged(["a", "x"], ["a"], ["a", "y", "y"]) == ["a", "y", "x"])
    }

    @Test("items with no identity (a command without a name, an English word with no letters) are told by their value")
    func noIdentity() {
        let nameless: J = .object(["prompt": .string("p")]), other: J = .object(["prompt": .string("q")])
        let merged = ICloudSync.listMerged(file: .array([nameless, other]), old: .array([nameless]), new: .array([]),
                                           key: ICloudSync.commandsKey)
        #expect(merged == .array([other]))
        #expect(Self.merged(["中文", "x"], ["中文"], ["中文", "y"], key: ICloudSync.englishWordsKey) == ["中文", "y", "x"])
    }

    @Test("thousands of words merge in linear time, each once, and the merge settles")
    func longLists() {
        let old = (0..<5000).map { "w\($0)" }
        let file = old + ["fileOnly"], new = Array(old.dropFirst(10)) + ["newOnly"]
        let clock = ContinuousClock()
        var out: [String]?
        let took = clock.measure { out = Self.merged(file, old, new) }
        #expect(took < .seconds(2))
        #expect(out?.count == 4992 && out?.first == "w10" && Set(out ?? []).count == 4992)
        // Applied again on its own result: nothing changes.
        #expect(Self.merged(out ?? [], old, new) == out)
    }

    @Test("an edit on one side and a removal on the other keep the edit; the writer's edit wins over the file's")
    func edits() {
        let c = { (name: String, prompt: String) -> J in .object(["name": .string(name), "prompt": .string(prompt)]) }
        let old: J = .array([c("alpha", "1"), c("beta", "1")])
        let fileEdited: J = .array([c("alpha", "file"), c("beta", "1")])
        #expect(ICloudSync.listMerged(file: fileEdited, old: old, new: .array([c("beta", "1")]), key: ICloudSync.commandsKey) == fileEdited)
        let both = ICloudSync.listMerged(file: fileEdited, old: old, new: .array([c("Alpha", "new"), c("beta", "1")]), key: ICloudSync.commandsKey)
        #expect(both == .array([c("Alpha", "new"), c("beta", "1")]))
    }

    @Test("an entry's items' times go into settings.json and come back; an older version's entry, with none, has each item as old as its list")
    func itemTimesInAnEntry() throws {
        let stamp = ICloudSync.Stamp(modified: Date(timeIntervalSince1970: 1_800_000_000), by: "A")
        let earlier = Date(timeIntervalSince1970: 1_799_990_000)
        let entry = ICloudSync.Entry(value: Self.words(["Acme", "Bolt"]), stamp: stamp, itemTimes: ["acme": earlier])
        let read = try #require(ICloudSync.Entry(json: entry.json))
        #expect(read.itemTimes == ["acme": earlier] && read.time(of: "acme") == earlier && read.time(of: "bolt") == stamp.modified)
        guard case var .object(fields) = entry.json else { throw CocoaError(.fileReadCorruptFile) }
        fields["itemsModified"] = nil  // as a version before 0.7.9 writes it
        let older = try #require(ICloudSync.Entry(json: .object(fields)))
        #expect(older == read && older.itemTimes == nil && older.time(of: "acme") == stamp.modified)
        // Never later than its list's stamp.
        let ahead = ICloudSync.Entry(value: nil, stamp: stamp, itemTimes: ["acme": stamp.modified.addingTimeInterval(60)])
        #expect(ahead.time(of: "acme") == stamp.modified)
    }

    @Test("a change keeps the times of the items it holds as they were, the others are as old as the change; lists of whole texts have none")
    func itemTimesOfAChange() {
        let stamp = ICloudSync.Stamp(modified: Date(timeIntervalSince1970: 1_800_000_000), by: "A")
        let earlier = Date(timeIntervalSince1970: 1_799_990_000)
        let record = ICloudSync.Entry(value: Self.words(["Acme", "Bolt", "Dune"]), stamp: stamp, itemTimes: ["acme": earlier, "bolt": earlier])
        let later = ICloudSync.Stamp(modified: stamp.modified.addingTimeInterval(60), by: "B")
        // Acme's case changed and Cobalt added: as old as the change (no time of their own); Bolt and Dune as they were.
        let change = ICloudSync.change(ICloudSync.hiddenWordsKey, Self.words(["ACME", "Bolt", "Cobalt", "Dune"]), stamp: later, on: record)
        #expect(change.itemTimes == ["bolt": earlier, "dune": stamp.modified])
        #expect(change.time(of: "acme") == later.modified && change.time(of: "cobalt") == later.modified)
        let removed = ICloudSync.Entry(value: Self.words(["你好"]), stamp: stamp)
        #expect(ICloudSync.change(ICloudSync.removedCandidatesKey, Self.words(["你好", "再见"]), stamp: later, on: removed).itemTimes == nil)
    }

    /// iCloud's commands refused here on their own (two of one name, "Kappa" and "kappa", from a hand-edited config on
    /// A), while B's merge of them with its own change passes (the merge makes them one): a save in Settings during
    /// that run records iCloud's entry as it is (`ICloudSyncEngine.snapshot`), not B's list from before the run, so A's
    /// deletion of them afterwards stays a deletion, and B's change and the save go up.
    @Test("a save during a run that merged a list of iCloud's refused on its own never brings back what another Mac deleted since",
          arguments: SaveMoment.duringTheRun)
    func aSaveDuringAMergeOfARefusedList(_ moment: SaveMoment) throws {
        let p = SyncedPair(.commands, "refusedMerge-\(moment)")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.customCommands.append(probeCommand("delta")) }
        p.a.edit(at: pt(10)) { $0.customCommands += [probeCommand("Kappa"), probeCommand("kappa")] }
        p.a.sync(at: pt(10))
        let saved = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { $0.customCommands.append(probeCommand("epsilon")) } }, moment).saved
        try #require(saved && p.b.commands.filter { $0.lowercased() == "kappa" }.count == 1 && p.b.commands.contains("delta"),
                     "setup: B merged A's commands with its own: \(p.report)")
        p.a.edit(at: pt(12)) { $0.customCommands.removeAll { $0.name.lowercased() == "kappa" } }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        #expect(!p.a.commands.contains { $0.lowercased() == "kappa" } && !p.b.commands.contains { $0.lowercased() == "kappa" },
                "Kappa, deleted on A, stays deleted (\(p.report))")
        #expect(p.both("delta") && p.both("epsilon"), "B's change and Settings' save go up (\(p.report))")
    }
}
