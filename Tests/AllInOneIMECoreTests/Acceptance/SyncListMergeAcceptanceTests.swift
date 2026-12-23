import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SyncedListKey: Sendable, CustomTestStringConvertible {
    let key: String
    let start: [String]
    let x: String, y: String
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

    func config(with items: [String]) -> Config {
        var c = Config.default
        prepare(&c)
        for item in items where !self.items(c).contains(item) { add(&c, item) }
        return c
    }
}

struct SyncedPair {
    let world: ProbeWorld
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
        a.edit(at: pt(4)) { list.add(&$0, list.start.last!) }
        a.sync(at: pt(4)); b.sync(at: pt(5)); a.sync(at: pt(6))
    }

    func items(_ mac: ProbeMac) -> [String] { list.items(mac.config) }

    var ready: Bool { Set(items(a)).isSuperset(of: list.start) && Set(items(b)).isSuperset(of: list.start) }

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

    @Test(arguments: SyncedListKey.all)
    func aSettingsSaveFromACopyOlderThanTheRunKeepsTheItemTheRunAdded(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "raceOut")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        let shown = p.b.config
        p.b.sync(at: pt(11))
        try p.b.save(from: shown, at: pt(11.5)) { list.add(&$0, list.y) }
        p.settle(from: 12)
        expectProbe(p.both(list.x), "\(list.key): the run's addition \(list.x) survives the late save (\(p.report))")
        expectProbe(p.both(list.y), "\(list.key): Settings' addition \(list.y) is kept (\(p.report))")
    }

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

    @Test(arguments: SyncedListKey.all)
    func aWriteFromAnOlderCopyAddsOnlyItsOwnItems(_ list: SyncedListKey) throws {
        let url = try SyncListFile.make(list.config(with: list.start))
        let old = list.config(with: list.start)
        try SyncListFile.write(list.config(with: list.start + [list.x]), from: old, to: url)
        try SyncListFile.write(list.config(with: list.start + [list.y]), from: old, to: url)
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

    @Test(arguments: SyncedListKey.all)
    func theRunsWriteAppliesItsDifferenceOnTopOfASettingsSave(_ list: SyncedListKey) throws {
        let old = list.config(with: list.start)
        let url = try SyncListFile.make(old)
        try SyncListFile.write(list.config(with: list.start + [list.y]), from: old, to: url)
        let run = list.config(with: list.start + [list.x])
        let written = try ICloudSync.writeConfig(run, readAs: old, keys: AIConfig.changedKeys(old, run), at: url)
        let now = list.items(try Config.load(from: url))
        #expect(now.contains(list.x) && now.contains(list.y), "\(list.key): both additions: \(now), written \(written)")
    }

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

    @Test(arguments: SyncedListKey.all)
    func aListReplacedOnOneMacOnlyArrivesWhole(_ list: SyncedListKey) {
        let p = SyncedPair(list, "replace")
        #expect(p.ready, Comment(rawValue: "setup: \(p.report)"))
        var replaced: [String]
        p.a.edit(at: pt(10)) { c in
            for item in list.items(c) { list.remove(&c, item) }
            list.add(&c, list.x); list.add(&c, list.y)
            if let first = c.outputLanguages.first { c.outputLanguage = first }
            if let first = c.inputLanguages.first { c.defaultInput = first }
        }
        replaced = p.items(p.a)
        expectProbe(replaced == [list.x, list.y], "\(list.key): replaced on A: \(replaced)")
        p.a.sync(at: pt(10))
        p.settle(from: 11)
        expectProbe(p.items(p.b) == replaced && p.items(p.a) == replaced, "\(list.key): \(replaced) on both (\(p.report))")
    }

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

    @Test func aReorderAloneArrivesAsItIs() {
        let p = SyncedPair(.commands, "reorderOnly")
        p.a.edit(at: pt(10)) { c in c.customCommands = ["gamma", "alpha", "beta"].compactMap { n in c.customCommands.first { $0.name == n } } }
        p.a.sync(at: pt(10))
        p.settle(from: 11)
        expectProbe(p.items(p.b) == ["gamma", "alpha", "beta"], "B: \(p.items(p.b))")
    }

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

    @Test(arguments: [true, false])
    func aCommandRemovedOnOneMacAndEditedOnTheOtherGoesByTheLaterOne(_ editIsNewer: Bool) {
        let p = SyncedPair(.commands, "rmVsEdit\(editIsNewer)")
        p.a.edit(at: pt(10)) { c in c.customCommands.removeAll { $0.name == "alpha" } }
        p.b.edit(at: pt(editIsNewer ? 11 : 9), Self.edit("alpha", "edited on B"))
        p.a.sync(at: pt(10))
        p.b.sync(at: pt(11))
        p.settle(from: 12)
        let want: String? = editIsNewer ? "edited on B" : nil
        expectProbe(Self.prompt("alpha", p.a) == want && Self.prompt("alpha", p.b) == want,
                    "A \(Self.prompt("alpha", p.a) ?? "-"), B \(Self.prompt("alpha", p.b) ?? "-"), want \(want ?? "no alpha")")
    }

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
    func save(from shown: Config, at: Date, _ change: (inout Config) -> Void) throws {
        var c = shown
        change(&c)
        try AIConfig.writing(c, from: shown, keys: AIConfig.changedKeys(shown, c), at: engine.configURL)
        probeTouch(engine.configURL, at)
    }
}

extension ICloudSyncEngine {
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
