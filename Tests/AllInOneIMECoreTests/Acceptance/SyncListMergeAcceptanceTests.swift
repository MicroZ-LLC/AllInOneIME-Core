import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests for plan row 7 (quality079 8-final-plan.md; 5-B3, 6-B3): a synced list keeps what each Mac added or
// removed. Written by an independent test author from the plan; the implementer may not edit them.
//
// The decided fix: for a list-valued key, apply the list's old→new difference (items added, items removed) to the
// other side's list instead of replacing the whole list. Two places replace a list whole today:
// - the writers of the config file (`AIConfig.writing` → `AIConfig.merged`, and the run's `ICloudSync.writeConfig` →
//   `keepingChanges`): a Settings save made from a copy without what a sync run applied puts the old list back;
// - a normal-mode run (`ICloudSync.plan`): when both Macs changed the same list since their last sync, the newer stamp's
//   whole list wins, and the other Mac's change is gone on both Macs.
// Each "old" here is the list as both Macs last synced it (this Mac's record, `ICloudSync.State.entries`), or the copy
// the writer read before its change.
//
// Decisions the tests take where the notes leave it open:
// - The same item changed on both Macs: the newer change of that item wins (the scalar rule, newest stamp, per item).
// - An item removed on one Mac and edited on the other: the edit is kept (never lose what a user typed).
// - A first sync (no common copy): the join's merge as today (both lists, iCloud's item on a clash).
//
// Two "Macs" share a temporary "iCloud Drive" (`ProbeWorld`, `ProbeMac` from ICloudSyncReviewTests). Nothing here
// touches iCloud, the user's config or the network.

/// A synced list-valued key: how to read its items (by the identity the sync matches them with), add one, remove one,
/// and the items the scenarios use.
struct SyncedListKey: Sendable, CustomTestStringConvertible {
    let key: String
    /// Both Macs hold these before each scenario (the last one added by a real, stamped change).
    let start: [String]
    /// Added on Mac A; added on Mac B.
    let x: String, y: String
    /// One of `start`, removed in the removal scenarios.
    let gone: String
    let prepare: @Sendable (inout Config) -> Void
    let items: @Sendable (Config) -> [String]
    let add: @Sendable (inout Config, String) -> Void
    let remove: @Sendable (inout Config, String) -> Void

    var testDescription: String { key }

    static let commands = SyncedListKey(
        key: ICloudSync.commandsKey, start: ["alpha", "beta", "gamma"], x: "delta", y: "epsilon", gone: "beta",
        prepare: { _ in }, items: { $0.customCommands.map(\.name) },
        add: { $0.customCommands.append(probeCommand($1)) },
        remove: { c, n in c.customCommands.removeAll { $0.name == n } })
    static let hiddenWords = SyncedListKey(
        key: ICloudSync.hiddenWordsKey, start: ["Acme", "Bolt", "Cobalt"], x: "Dune", y: "Ember", gone: "Bolt",
        prepare: { $0.iCloudSync.hiddenWords = true }, items: { $0.redaction.customWords },
        add: { $0.redaction.customWords.append($1) },
        remove: { c, w in c.redaction.customWords.removeAll { $0 == w } })
    static let outputLanguages = SyncedListKey(
        key: "outputLanguages", start: ["en", "zh", "ko"], x: "ja", y: "fr", gone: "zh",
        prepare: { _ in }, items: { $0.outputLanguages.map(\.code) },
        add: { $0.outputLanguages.append(OutputLanguage($1)) },
        remove: { c, l in c.outputLanguages.removeAll { $0.code == l } })
    static let inputLanguages = SyncedListKey(
        key: "inputLanguages", start: ["zh", "en", "fr"], x: "ko", y: "hi", gone: "en",
        prepare: { _ in }, items: { $0.inputLanguages.map(\.rawValue) },
        add: { $0.inputLanguages.append(Language(rawValue: $1)!) },
        remove: { c, l in c.inputLanguages.removeAll { $0.rawValue == l } })
    static let fuzzyPinyin = SyncedListKey(
        key: "fuzzyPinyin", start: ["z-zh", "c-ch", "s-sh"], x: "n-l", y: "f-h", gone: "c-ch",
        prepare: { _ in }, items: { $0.fuzzyPinyin },
        add: { $0.fuzzyPinyin.append($1) },
        remove: { c, p in c.fuzzyPinyin.removeAll { $0 == p } })
    static let englishWords = SyncedListKey(
        key: ICloudSync.englishWordsKey, start: ["Zorblax", "Quintor", "Vexmir"], x: "Plontik", y: "Grevzan", gone: "Quintor",
        prepare: { _ in }, items: { $0.englishWords },
        add: { $0.englishWords.append($1) },
        remove: { c, w in c.englishWords.removeAll { $0 == w } })
    /// An English word the user added is in both lists (`addedEnglishWords` and the words offered), as Settings adds it.
    static let addedEnglishWords = SyncedListKey(
        key: ICloudSync.addedEnglishWordsKey, start: ["Zorblax", "Quintor", "Vexmir"], x: "Plontik", y: "Grevzan", gone: "Quintor",
        prepare: { _ in }, items: { $0.addedEnglishWords },
        add: { $0.addedEnglishWords.append($1); $0.englishWords.append($1) },
        remove: { c, w in c.addedEnglishWords.removeAll { $0 == w }; c.englishWords.removeAll { $0 == w } })
    static let removedCandidates = SyncedListKey(
        key: ICloudSync.removedCandidatesKey, start: ["你好吗", "谢谢你", "再见了"], x: "早上好", y: "晚安呀", gone: "谢谢你",
        prepare: { _ in }, items: { $0.removedCandidates },
        add: { $0.removedCandidates.append($1) },
        remove: { c, w in c.removedCandidates.removeAll { $0 == w } })

    static let all: [SyncedListKey] = [commands, hiddenWords, outputLanguages, inputLanguages, fuzzyPinyin, englishWords,
                                       addedEnglishWords, removedCandidates]

    /// `Config.default` (prepared) holding `items`, in that order, after whatever the default has.
    func config(with items: [String]) -> Config {
        var c = Config.default
        prepare(&c)
        for item in items where !self.items(c).contains(item) { add(&c, item) }
        return c
    }
}

/// Two Macs that synced `list.start` both ways: every record a real stamp (not a join's), nothing pending. With
/// `stampedEdit` false (round 2), the Macs only joined: A put `list.start` up as it joined and B took it, so both
/// records are A's joining stamp (the shared snapshot a join leaves, `Stamp.joining`), and nothing was changed since.
struct SyncedPair {
    let world: ProbeWorld
    /// The "iCloud Drive" both Macs share.
    let drive: URL
    let a: ProbeMac, b: ProbeMac
    let list: SyncedListKey

    init(_ list: SyncedListKey, _ name: String, stampedEdit: Bool = true) {
        self.list = list
        world = ProbeWorld()
        drive = world.drive(name)
        a = ProbeMac("\(name)-A", in: world, drive: drive) { c in
            list.prepare(&c)
            for item in (stampedEdit ? list.start.dropLast() : list.start[...]) where !list.items(c).contains(item) { list.add(&c, item) }
        }
        b = ProbeMac("\(name)-B", in: world, drive: drive) { list.prepare(&$0) }
        a.sync(at: pt(1)); b.sync(at: pt(2)); a.sync(at: pt(3))
        guard stampedEdit else { return }
        // A real change on top of the join, so that the scenarios start from a normal run.
        a.edit(at: pt(4)) { list.add(&$0, list.start.last!) }
        a.sync(at: pt(4)); b.sync(at: pt(5)); a.sync(at: pt(6))
    }

    func items(_ mac: ProbeMac) -> [String] { list.items(mac.config) }

    /// The setup held: both Macs have `start`.
    var ready: Bool { Set(items(a)).isSuperset(of: list.start) && Set(items(b)).isSuperset(of: list.start) }

    /// Runs both Macs until they agree (a few rounds after the scenario's last run).
    func settle(from minute: Double) {
        for i in 0..<3 {
            a.sync(at: pt(minute + Double(2 * i)))
            b.sync(at: pt(minute + Double(2 * i) + 1))
        }
    }

    func has(_ item: String, on mac: ProbeMac) -> Bool { items(mac).contains(item) }
    func both(_ item: String) -> Bool { has(item, on: a) && has(item, on: b) }
    func neither(_ item: String) -> Bool { !has(item, on: a) && !has(item, on: b) }
    var report: String { "A: \(items(a)), B: \(items(b))" }
}

@Suite(.serialized)
struct SyncListMergeAcceptanceTests {
    // MARK: - (c) and (a): both Macs add, either one's run first

    /// A adds X and syncs; then B, which has not seen it, adds Y and syncs (B's change the newer). Today B's whole list
    /// wins and X is lost on both Macs.
    @Test(arguments: SyncedListKey.all)
    func itemsAddedOnBothMacsAreKeptWhenTheLaterAdditionSyncsSecond(_ list: SyncedListKey) {
        let p = SyncedPair(list, "addAB")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.both(list.x), "\(list.key): A's addition \(list.x) is kept on both Macs (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): B's addition \(list.y) is kept on both Macs (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(list.key): nothing else lost (\(p.report))")
    }

    /// B adds Y while offline (not synced); A adds X and syncs; then B syncs (A's change the newer). Today B takes A's
    /// whole list and Y is lost on both Macs.
    @Test(arguments: SyncedListKey.all)
    func itemsAddedOnBothMacsAreKeptWhenTheEarlierAdditionSyncsSecond(_ list: SyncedListKey) {
        let p = SyncedPair(list, "addBA")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.both(list.x), "\(list.key): A's addition \(list.x) is kept on both Macs (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): B's offline addition \(list.y) is kept on both Macs (\(p.report))")
    }

    // MARK: - Removals stay removed while the other Mac adds

    /// A removes an item and syncs; then B adds one (newer). Today B's whole list wins and the removed item comes back.
    @Test(arguments: SyncedListKey.all)
    func anItemRemovedOnOneMacStaysRemovedWhenTheOtherAddsLater(_ list: SyncedListKey) {
        let p = SyncedPair(list, "rmAdd")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.neither(list.gone), "\(list.key): \(list.gone) removed on A stays removed (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): B's addition \(list.y) is kept (\(p.report))")
    }

    /// B adds an item offline; A removes another and syncs (newer); then B syncs. Today B takes A's list: B's addition
    /// is lost.
    @Test(arguments: SyncedListKey.all)
    func anItemRemovedOnOneMacStaysRemovedWhenTheOtherAddedEarlier(_ list: SyncedListKey) {
        let p = SyncedPair(list, "addRm")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.neither(list.gone), "\(list.key): \(list.gone) removed on A stays removed (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): B's offline addition \(list.y) is kept (\(p.report))")
    }

    // MARK: - The run/Settings race (6-B3), both writer orders

    /// B's run applies A's addition X; Settings on B saves its list with Y added between the run's read and its write
    /// (the comment's "Known limit" in ICloudSyncEngine.run). Today the save wins locally, goes up next run as B's newer
    /// change, and X is lost on both Macs.
    @Test(arguments: SyncedListKey.all)
    func aSettingsSaveDuringARunKeepsTheItemTheRunAdded(_ list: SyncedListKey) {
        let p = SyncedPair(list, "raceIn")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.engine.runSavingDuringTheWrite(at: pt(11)) { list.add(&$0, list.y) }
        p.settle(from: 12)
        expectProbe(p.both(list.x), "\(list.key): the run's addition \(list.x) survives the save (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): Settings' addition \(list.y) is kept (\(p.report))")
    }

    /// The other writer order: B's run writes A's addition X, then a Settings save made from the copy it had before the
    /// run (its reload not landed yet) adds Y. Today `AIConfig.merged` writes Settings' list whole: X is dropped here,
    /// and goes from iCloud next run.
    @Test(arguments: SyncedListKey.all)
    func aSettingsSaveFromACopyOlderThanTheRunKeepsTheItemTheRunAdded(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "raceOut")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        let shown = p.b.config  // what Settings shows on B, read before the run
        p.b.sync(at: pt(11))
        try p.b.save(from: shown, at: pt(11.5)) { list.add(&$0, list.y) }
        p.settle(from: 12)
        expectProbe(p.both(list.x), "\(list.key): the run's addition \(list.x) survives the late save (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): Settings' addition \(list.y) is kept (\(p.report))")
    }

    /// B's run applies A's removal; Settings on B saves its list (still holding the item) with Y added during the run.
    /// Today the removed item comes back on both Macs.
    @Test(arguments: SyncedListKey.all)
    func aSettingsSaveDuringARunDoesNotBringBackTheItemTheRunRemoved(_ list: SyncedListKey) {
        let p = SyncedPair(list, "raceRmIn")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10))
        p.b.engine.runSavingDuringTheWrite(at: pt(11)) { list.add(&$0, list.y) }
        p.settle(from: 12)
        expectProbe(p.neither(list.gone), "\(list.key): \(list.gone) removed on A stays removed (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): Settings' addition \(list.y) is kept (\(p.report))")
    }

    /// The other writer order for a removal: the run removes the item, then a save from the older copy adds Y.
    @Test(arguments: SyncedListKey.all)
    func aSettingsSaveFromACopyOlderThanTheRunDoesNotBringBackTheItemTheRunRemoved(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "raceRmOut")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10))
        let shown = p.b.config
        p.b.sync(at: pt(11))
        try p.b.save(from: shown, at: pt(11.5)) { list.add(&$0, list.y) }
        p.settle(from: 12)
        expectProbe(p.neither(list.gone), "\(list.key): \(list.gone) removed on A stays removed (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): Settings' addition \(list.y) is kept (\(p.report))")
    }

    // MARK: - The writers alone (one Mac, one file)

    /// `AIConfig.writing` from an older copy: only that writer's difference goes into the file's list.
    @Test(arguments: SyncedListKey.all)
    func aWriteFromAnOlderCopyAddsOnlyItsOwnItems(_ list: SyncedListKey) throws {
        let url = try SyncListFile.make(list.config(with: list.start))
        let old = list.config(with: list.start)
        try SyncListFile.write(list.config(with: list.start + [list.x]), from: old, to: url)  // another writer
        try SyncListFile.write(list.config(with: list.start + [list.y]), from: old, to: url)  // the older copy's save
        let now = list.items(try Config.load(from: url))
        #expect(now.contains(list.x), "\(list.key): the other writer's \(list.x) stays: \(now)")
        #expect(now.contains(list.y), "\(list.key): this writer's \(list.y) is added: \(now)")
        #expect(list.start.allSatisfy(now.contains), "\(list.key): \(now)")
    }

    @Test(arguments: SyncedListKey.all)
    func aWriteFromAnOlderCopyDoesNotBringBackAnItemRemovedMeanwhile(_ list: SyncedListKey) throws {
        let url = try SyncListFile.make(list.config(with: list.start))
        let old = list.config(with: list.start)
        var removed = old
        list.remove(&removed, list.gone)
        try SyncListFile.write(removed, from: old, to: url)
        try SyncListFile.write(list.config(with: list.start + [list.y]), from: old, to: url)
        let now = list.items(try Config.load(from: url))
        #expect(!now.contains(list.gone), "\(list.key): \(list.gone) removed meanwhile stays removed: \(now)")
        #expect(now.contains(list.y), "\(list.key): \(now)")
    }

    /// The run's write (`ICloudSync.writeConfig`) over a list Settings changed since the run read it: the run's
    /// difference goes on top of Settings' list, and the key counts as written.
    @Test(arguments: SyncedListKey.all)
    func theRunsWriteAppliesItsDifferenceOnTopOfASettingsSave(_ list: SyncedListKey) throws {
        let old = list.config(with: list.start)
        let url = try SyncListFile.make(old)
        try SyncListFile.write(list.config(with: list.start + [list.y]), from: old, to: url)  // Settings
        let run = list.config(with: list.start + [list.x])
        let written = try ICloudSync.writeConfig(run, readAs: old, keys: AIConfig.changedKeys(old, run), at: url)
        let now = list.items(try Config.load(from: url))
        #expect(now.contains(list.x) && now.contains(list.y), "\(list.key): both additions: \(now), written \(written)")
    }

    // MARK: - Must not change

    /// The same difference written twice (a save retried, a merge run again): no item twice, the same file.
    @Test(arguments: SyncedListKey.all)
    func aDifferenceAppliedTwiceAddsNothingTwice(_ list: SyncedListKey) throws {
        let old = list.config(with: list.start)
        let url = try SyncListFile.make(old)
        let new = list.config(with: list.start + [list.y])
        try SyncListFile.write(new, from: old, to: url)
        let once = list.items(try Config.load(from: url))
        try SyncListFile.write(new, from: old, to: url)
        let twice = list.items(try Config.load(from: url))
        #expect(once == twice, "\(list.key): \(once) then \(twice)")
        #expect(Set(twice).count == twice.count, "\(list.key): no item twice: \(twice)")
    }

    /// A list replaced on one Mac only (every item different) reaches the other as it is, in its order.
    @Test(arguments: SyncedListKey.all)
    func aListReplacedOnOneMacOnlyArrivesWhole(_ list: SyncedListKey) {
        let p = SyncedPair(list, "replace")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        var replaced: [String]
        p.a.edit(at: pt(10)) { c in
            for item in list.items(c) { list.remove(&c, item) }
            list.add(&c, list.x); list.add(&c, list.y)
            // The language in use and the default input lead their lists (`Config.normalizeLanguages`).
            if let first = c.outputLanguages.first { c.outputLanguage = first }
            if let first = c.inputLanguages.first { c.defaultInput = first }
        }
        replaced = p.items(p.a)
        expectProbe(replaced == [list.x, list.y], "\(list.key): replaced on A: \(replaced)")
        p.a.sync(at: pt(10))
        p.settle(from: 11)
        expectProbe(p.items(p.b) == replaced && p.items(p.a) == replaced, "\(list.key): \(replaced) on both (\(p.report))")
    }

    /// After a merge, more runs change nothing and put nothing up: no item twice, the same list on both Macs.
    @Test(arguments: SyncedListKey.all)
    func aMergedListSettlesWithNoDuplicates(_ list: SyncedListKey) {
        let p = SyncedPair(list, "settle")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        let before = (p.items(p.a), p.items(p.b))
        let ra = p.a.sync(at: pt(30)), rb = p.b.sync(at: pt(31))
        expectProbe(!ra.uploaded.contains(list.key) && !rb.uploaded.contains(list.key), "\(list.key): \(ra.uploaded), \(rb.uploaded)")
        expectProbe(p.items(p.a) == before.0 && p.items(p.b) == before.1 && before.0 == before.1, "\(list.key): \(p.report)")
        expectProbe(Set(before.0).count == before.0.count, "\(list.key): no item twice: \(before.0)")
    }

    /// Both Macs end with the same order, the items they had keeping theirs.
    @Test(arguments: [SyncedListKey.commands, .hiddenWords, .outputLanguages, .removedCandidates])
    func aMergeKeepsTheOrderOfTheItemsBothHad(_ list: SyncedListKey) {
        let p = SyncedPair(list, "order")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.items(p.a) == p.items(p.b), "\(list.key): the same order on both (\(p.report))")
        expectProbe(p.items(p.a).filter(list.start.contains) == list.start, "\(list.key): \(list.start) in order (\(p.report))")
    }
}

/// The per-item scenarios, on the custom commands (identified by name, ignoring case) and the output languages (by code;
/// the first is the one in use).
@Suite(.serialized)
struct SyncListMergeItemAcceptanceTests {
    static func edit(_ name: String, _ prompt: String) -> @Sendable (inout Config) -> Void {
        { c in
            if let i = c.customCommands.firstIndex(where: { $0.name == name }) { c.customCommands[i].prompt = prompt }
        }
    }
    static func prompt(_ name: String, _ mac: ProbeMac) -> String? {
        mac.config.customCommands.first { $0.name == name }?.prompt
    }

    /// (a) A adds a command while B, not having it yet, edits another (B the newer). Today B's list wins: the addition
    /// is lost.
    @Test func aCommandAddedOnOneMacSurvivesAnEditOfAnotherOnTheOther() {
        let p = SyncedPair(.commands, "addEdit")
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11), Self.edit("alpha", "edited on B"))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.both("delta"), "delta kept (\(p.report))")
        expectProbe(Self.prompt("alpha", p.a) == "edited on B" && Self.prompt("alpha", p.b) == "edited on B", "B's edit kept")
    }

    /// (b) A removes a command while B edits another, either one the newer: the removal and the edit both hold.
    @Test(arguments: [true, false])
    func aCommandRemovedOnOneMacStaysRemovedWhileTheOtherEditsAnother(_ editIsNewer: Bool) {
        let p = SyncedPair(.commands, "rmEdit\(editIsNewer)")
        p.a.edit(at: pt(10)) { c in c.customCommands.removeAll { $0.name == "beta" } }
        p.b.edit(at: pt(editIsNewer ? 11 : 9), Self.edit("alpha", "edited on B"))
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.neither("beta"), "beta removed on A stays removed (\(p.report))")
        expectProbe(Self.prompt("alpha", p.a) == "edited on B" && Self.prompt("alpha", p.b) == "edited on B",
                    "B's edit kept: A \(Self.prompt("alpha", p.a) ?? "-"), B \(Self.prompt("alpha", p.b) ?? "-")")
    }

    /// (d) A reorders the commands while B adds one (newer): A's order of the commands both had, B's addition, the same
    /// on both Macs.
    @Test func aReorderOnOneMacAndAnAdditionOnTheOtherBothHold() {
        let p = SyncedPair(.commands, "reorder")
        p.a.edit(at: pt(10)) { c in c.customCommands = ["gamma", "alpha", "beta"].compactMap { n in c.customCommands.first { $0.name == n } } }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.both("delta"), "B's addition kept (\(p.report))")
        expectProbe(p.items(p.a).filter { $0 != "delta" } == ["gamma", "alpha", "beta"], "A's order kept (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "the same order on both (\(p.report))")
    }

    /// (d) A switches the output language in use (moves one to the front) while B adds a language (newer): the one in use
    /// stays A's choice, and B's language is there.
    @Test func switchingTheLanguageInUseOnOneMacAndAddingOneOnTheOtherBothHold() {
        let p = SyncedPair(.outputLanguages, "inUse")
        p.a.edit(at: pt(10)) { c in
            c.outputLanguage = OutputLanguage("ko")
            c.outputLanguages = [OutputLanguage("ko")] + c.outputLanguages.filter { $0.code != "ko" }
        }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { $0.outputLanguages.append(OutputLanguage("fr")) }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.both("fr"), "B's language kept (\(p.report))")
        expectProbe(p.items(p.a).first == "ko" && p.items(p.b).first == "ko", "A's language in use on both (\(p.report))")
    }

    /// A plain reorder on one Mac (nothing else changed anywhere) arrives as it is.
    @Test func aReorderAloneArrivesAsItIs() {
        let p = SyncedPair(.commands, "reorderOnly")
        p.a.edit(at: pt(10)) { c in c.customCommands = ["gamma", "alpha", "beta"].compactMap { n in c.customCommands.first { $0.name == n } } }
        p.a.sync(at: pt(10))
        p.settle(from: 11)
        expectProbe(p.items(p.b) == ["gamma", "alpha", "beta"], "B: \(p.items(p.b))")
    }

    /// (e) The same command edited on both Macs: the newer edit wins on both (the scalar rule, per item), either order.
    @Test(arguments: [true, false])
    func theSameCommandEditedOnBothMacsTakesTheNewerEdit(_ bIsNewer: Bool) {
        let p = SyncedPair(.commands, "editEdit\(bIsNewer)")
        p.a.edit(at: pt(10), Self.edit("alpha", "edited on A"))
        p.b.edit(at: pt(bIsNewer ? 11 : 9), Self.edit("alpha", "edited on B"))
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        let newer = bIsNewer ? "edited on B" : "edited on A"
        expectProbe(Self.prompt("alpha", p.a) == newer && Self.prompt("alpha", p.b) == newer,
                    "A \(Self.prompt("alpha", p.a) ?? "-"), B \(Self.prompt("alpha", p.b) ?? "-"), want \(newer)")
        expectProbe(p.items(p.a).count == 3 && p.items(p.b).count == 3, "one alpha (\(p.report))")
    }

    /// (f) A command removed on A and edited on B, either one the newer: the edit is kept (a user's text is never lost),
    /// on both Macs.
    @Test(arguments: [true, false])
    func aCommandRemovedOnOneMacAndEditedOnTheOtherKeepsTheEdit(_ editIsNewer: Bool) {
        let p = SyncedPair(.commands, "rmVsEdit\(editIsNewer)")
        p.a.edit(at: pt(10)) { c in c.customCommands.removeAll { $0.name == "alpha" } }
        p.b.edit(at: pt(editIsNewer ? 11 : 9), Self.edit("alpha", "edited on B"))
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(Self.prompt("alpha", p.a) == "edited on B" && Self.prompt("alpha", p.b) == "edited on B",
                    "the edit kept: A \(Self.prompt("alpha", p.a) ?? "-"), B \(Self.prompt("alpha", p.b) ?? "-")")
    }

    /// (g) No common copy (first sync of two Macs with different commands): both lists, iCloud's command on a name clash,
    /// the replaced one reported (the join's merge, as today).
    @Test func aFirstSyncMergesBothListsAndIcloudsCommandWinsAClash() {
        let w = ProbeWorld()
        let g = w.drive("first")
        let a = ProbeMac("first-A", in: w, drive: g) { $0.customCommands = [probeCommand("alpha"), probeCommand("shared")] }
        let b = ProbeMac("first-B", in: w, drive: g) {
            var mine = probeCommand("shared")
            mine.prompt = "B's own"
            $0.customCommands = [probeCommand("beta"), mine]
        }
        a.sync(at: pt(1))
        let report = b.sync(at: pt(2))
        a.sync(at: pt(3)); b.sync(at: pt(4)); a.sync(at: pt(5))
        expectProbe(a.commands == ["alpha", "beta", "shared"] && b.commands == ["alpha", "beta", "shared"], "A \(a.commands), B \(b.commands)")
        expectProbe(b.config.customCommands.first { $0.name == "shared" }?.prompt == "do shared", "iCloud's shared wins")
        expectProbe(report.replacedCommands == ["shared"], "\(report.replacedCommands)")
    }

    // MARK: - Scalars: unchanged

    /// The same scalar set on both Macs: the newer wins on both, either order.
    @Test(arguments: [true, false])
    func theSameScalarSetOnBothMacsTakesTheNewer(_ bIsNewer: Bool) {
        let p = SyncedPair(.commands, "scalar\(bIsNewer)")
        p.a.edit(at: pt(10)) { $0.maxTokens = 2500 }
        p.b.edit(at: pt(bIsNewer ? 11 : 9)) { $0.maxTokens = 3000 }
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        let newer = bIsNewer ? 3000 : 2500
        expectProbe(p.a.config.maxTokens == newer && p.b.config.maxTokens == newer, "A \(p.a.config.maxTokens), B \(p.b.config.maxTokens)")
    }

    /// Different scalars set on each Mac: both changes hold.
    @Test func differentScalarsSetOnEachMacBothHold() {
        let p = SyncedPair(.commands, "scalars")
        p.a.edit(at: pt(10)) { $0.maxTokens = 2500 }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { $0.typeOut = true }
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        expectProbe(p.a.config.maxTokens == 2500 && p.b.config.maxTokens == 2500, "maxTokens")
        expectProbe(p.a.config.typeOut && p.b.config.typeOut, "typeOut")
    }
}

/// A config file in a temporary folder, and Settings' kind of write into it (`AIConfig.writing`, the changed keys).
enum SyncListFile {
    static func make(_ config: Config) throws -> URL {
        let dir = TestScratch.temporary("aio-sync-list-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("config.json")
        try config.write(to: url)
        return url
    }

    static func write(_ config: Config, from old: Config, to url: URL) throws {
        try AIConfig.writing(config, from: old, keys: AIConfig.changedKeys(old, config), at: url)
    }
}

extension ProbeMac {
    /// A Settings save of `change` made on `shown` (a copy read earlier), as `SettingsStore.save` writes it.
    func save(from shown: Config, at: Date, _ change: (inout Config) -> Void) throws {
        var c = shown
        change(&c)
        try AIConfig.writing(c, from: shown, keys: AIConfig.changedKeys(shown, c), at: engine.configURL)
        probeTouch(engine.configURL, at)
    }
}

extension ICloudSyncEngine {
    /// One run at `at` during which Settings saves `change` (on the file as the run read it) just before the run writes.
    func runSavingDuringTheWrite(at: Date, _ change: @escaping (inout Config) -> Void) {
        var e = self
        e.now = { at }
        e.writeConfig = { config, old, keys, url in
            let before = try Config.load(from: url)
            var user = before
            change(&user)
            try AIConfig.writing(user, from: before, keys: AIConfig.changedKeys(before, user), at: url)
            probeTouch(url, at)
            return try ICloudSync.writeConfig(config, readAs: old, keys: keys, at: url)
        }
        _ = e.run()
    }
}
