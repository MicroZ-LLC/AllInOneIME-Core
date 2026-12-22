import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private final class OlderMac {
    typealias Entry = ICloudSync.Entry

    static let keysWithABase: Set<String> = [ICloudSync.commandsKey, ICloudSync.hiddenWordsKey, ICloudSync.englishWordsKey,
                                             ICloudSync.addedEnglishWordsKey, ICloudSync.removedCandidatesKey]
    static let id = "mac-on-0.7.8"

    let settingsURL: URL
    private(set) var config = Config.default
    private var records: [String: Entry] = [:]
    private var editedAt: Date?

    init(_ list: SyncedListKey, drive: URL) {
        settingsURL = SyncDriveText.settingsURL(drive)
        config.iCloudSync.enabled = true
        list.prepare(&config)
    }

    func edit(at date: Date, _ change: (inout Config) -> Void) {
        change(&config)
        editedAt = date
    }

    private static func asItReadsAndWrites(_ entry: Entry) -> Entry? {
        SyncedPair.previousEntries(["outputLanguages": entry.json])["outputLanguages"].flatMap(Entry.init(json:))
    }

    private func values() -> [String: AIConfig.JSONValue] {
        ICloudSync.values(of: config, in: config.iCloudSync.categories)
    }

    private func changed(_ key: String, to value: AIConfig.JSONValue?, on record: Entry, at date: Date) -> Entry? {
        let based = Self.keysWithABase.contains(key)
        return Self.asItReadsAndWrites(Entry(value: value, stamp: ICloudSync.Stamp(modified: date, by: Self.id),
                                             base: based ? record.base ?? record.stamp : nil))
    }

    @discardableResult
    func sync(at now: Date) throws -> [String] {
        var file = try SyncedPair.object(at: settingsURL)
        let local = values()
        var outgoing: [String: Entry] = [:], incoming: [String: Entry] = [:]
        for key in SyncedListKey.all.map(\.key) {
            guard let value = local[key], let theirs = file[key].flatMap(Entry.init(json:)).flatMap(Self.asItReadsAndWrites) else { continue }
            var mine = records[key]
            if let record = mine, record.value != value {
                let date = max(min(editedAt ?? now, now), record.stamp.modified.addingTimeInterval(0.001))
                mine = changed(key, to: value, on: record, at: date)
            }
            if let mine, mine.stamp >= theirs.stamp {
                if mine.stamp > theirs.stamp { outgoing[key] = mine }
                records[key] = mine
            } else {
                records[key] = theirs
                if theirs.value != value { incoming[key] = theirs }
            }
        }
        if !incoming.isEmpty {
            let result = ICloudSync.applying(incoming.mapValues(\.value), to: config, environment: .init())
            try #require(result.rejected.isEmpty, "0.7.8 takes what iCloud holds (\(result.rejected))")
            (config, editedAt) = (result.config, nil)
            let after = values()
            for key in result.applied {
                if let entry = incoming[key] { records[key] = Entry(value: after[key], stamp: entry.stamp, base: entry.base) }
                if key == ICloudSync.englishWordsKey, let record = records[key],
                   ICloudSync.addsWords(after[key], to: incoming[key]?.value ?? local[key]) {
                    records[key] = changed(key, to: after[key], on: record, at: now)
                    outgoing[key] = records[key]
                }
            }
        }
        if !outgoing.isEmpty {
            file.merge(SyncedPair.previousEntries(outgoing.mapValues(\.json))) { _, new in new }
            try SyncedPair.write(file, to: settingsURL)
        }
        return outgoing.keys.sorted()
    }
}

private enum LatestEntry: String, CaseIterable, Sendable {
    case join, change, changeOnTop, merge, joinMerge, removal, changeAfterAnOlderOne
}

private struct MixedRig {
    let p: SyncedPair
    let old: OlderMac
    let what: String
    private(set) var newer: [ProbeMac]
    var list: SyncedListKey { p.list }
    var second: String { list.start[2] }

    init(_ list: SyncedListKey, _ latest: LatestEntry, _ scenario: String) throws {
        what = "\(list.key), \(scenario), latest entry from \(latest.rawValue)"
        p = SyncedPair(list, "older-\(list.key)-\(latest.rawValue)", stampedEdit: latest != .join)
        try #require(p.ready, "setup \(what): \(p.report)")
        newer = [p.a, p.b]
        old = OlderMac(list, drive: p.drive)
        try old.sync(at: pt(7))
        switch latest {
        case .join: break
        case .change: try aAddsX(at: 10)
        case .changeOnTop:
            try aAddsX(at: 10)
            p.b.edit(at: pt(12)) { list.add(&$0, list.y) }
        case .merge:
            p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
            p.b.edit(at: pt(11)) { list.add(&$0, list.y) }
            p.a.sync(at: pt(11.5))
        case .joinMerge:
            newer.append(p.third("older-C") { list.add(&$0, list.own) })
            newer[2].sync(at: pt(10))
        case .removal:
            try aAddsX(at: 10)
            p.b.edit(at: pt(12)) { list.remove(&$0, list.x) }
        case .changeAfterAnOlderOne:
            old.edit(at: pt(8)) { list.add(&$0, list.y) }
            try old.sync(at: pt(8.5))
            p.b.sync(at: pt(9))
            try aAddsX(at: 10)
        }
        for (index, mac) in newer.reversed().enumerated() { mac.sync(at: pt(13 + Double(index) / 2)) }
        p.a.sync(at: pt(15))
        p.b.sync(at: pt(16))
        try old.sync(at: pt(19))
        let lists = held.map(Set.init)
        try #require(lists.allSatisfy { $0 == lists[0] && $0.isSuperset(of: list.start) }, "setup \(what): \(held)")
    }

    private func aAddsX(at minute: Double) throws {
        p.a.edit(at: pt(minute)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(minute + 0.5))
        p.b.sync(at: pt(minute + 1))
        try #require(p.both(list.x), "setup \(what): \(p.report)")
    }

    var configs: [Config] { newer.map(\.config) + [old.config] }
    var held: [[String]] { configs.map(list.items) }

    func olderRemoves(_ item: String, at minute: Double) throws {
        try #require(list.items(old.config).contains(item), "setup \(what): 0.7.8 holds \(item) (\(held))")
        old.edit(at: pt(minute)) { list.remove(&$0, item) }
        let uploaded = try old.sync(at: pt(minute + 0.5))
        try #require(uploaded.contains(list.key), "setup \(what): 0.7.8 put its removal up (\(uploaded))")
    }

    func rounds(from minute: Double, bFirst: Bool = false, count: Int = 3) throws {
        let order = bFirst ? [p.b, p.a] + newer.dropFirst(2) : newer
        for round in 0..<count {
            for (index, mac) in order.enumerated() { mac.sync(at: pt(minute + Double(round) + Double(index) / 10)) }
            try old.sync(at: pt(minute + Double(round) + 0.5))
        }
    }

    func expect(_ items: Set<String>, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        expectProbe(held.allSatisfy { Set($0) == items }, "\(what), \(when): every Mac holds \(items.sorted()) (\(held))",
                    sourceLocation: sourceLocation)
    }

    func expectGone(_ item: String, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        expectProbe(held.allSatisfy { !$0.contains(item) }, "\(what), \(when): \(item) is gone on every Mac (\(held))",
                    sourceLocation: sourceLocation)
    }

    func expectKept(_ item: String, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        expectProbe(held.allSatisfy { $0.contains(item) }, "\(what), \(when): \(item) is on every Mac (\(held))",
                    sourceLocation: sourceLocation)
    }

    func expectQuiet(from minute: Double, sourceLocation: SourceLocation = #_sourceLocation) throws {
        expectProbe(held.allSatisfy { $0 == held[0] }, "\(what): the Macs agree (\(held))", sourceLocation: sourceLocation)
        let before = try Data(contentsOf: p.settingsURL)
        var uploads: [[String]] = []
        for round in 0..<2 {
            for (index, mac) in newer.enumerated() { uploads.append(mac.sync(at: pt(minute + Double(round) + Double(index) / 10)).uploaded) }
            uploads.append(try old.sync(at: pt(minute + Double(round) + 0.5)))
        }
        expectProbe(uploads.allSatisfy(\.isEmpty), "\(what): further syncs upload nothing (\(uploads))", sourceLocation: sourceLocation)
        expectProbe(try Data(contentsOf: p.settingsURL) == before, "\(what): settings.json is untouched", sourceLocation: sourceLocation)
    }
}

private struct SecondRemoval: Sendable, CustomTestStringConvertible {
    enum Between: String, CaseIterable, Sendable { case nobodySyncs, newerMacsSync, everyMacSyncs }

    let list: SyncedListKey
    let between: Between

    var mayComeBack: Bool { !OlderMac.keysWithABase.contains(list.key) && between != .nobodySyncs }

    var testDescription: String { "\(list.key), \(between.rawValue) between" }

    static let all: [SecondRemoval] = SyncedListKey.all.flatMap { list in
        Between.allCases.map { SecondRemoval(list: list, between: $0) }
    }.filter { $0.between != .nobodySyncs || $0.list.mergedOnJoin }
}

private enum EditTime: String, CaseIterable, Sendable {
    case earlierAndSeen, earlierOffline, laterOffline, laterAndUpFirst

    var minute: Double { self == .earlierAndSeen ? 17 : self == .earlierOffline ? 19.5 : 21 }
    var wins: Bool { self == .laterOffline || self == .laterAndUpFirst }
}

private struct TwoForms: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let forms: [String]

    static let all = [
        TwoForms(testDescription: "accented letter", forms: ["caf\u{E9}", "cafe\u{301}"]),
        TwoForms(testDescription: "Hangul syllable", forms: ["\u{D55C}", "\u{1112}\u{1161}\u{11AB}"]),
        TwoForms(testDescription: "Vietnamese word", forms: ["Vi\u{1EC7}t", "Vie\u{323}\u{302}t"]),
    ]
}

@Suite
struct SyncOlderVersionRemovalAcceptanceTests {
    private static let based = SyncedListKey.all.filter { OlderMac.keysWithABase.contains($0.key) }
    private static let edited: [EditableItem] = EditableItem.all
    private static let unicodeLists: [SyncedListKey] = [.hiddenWords, .removedCandidates]

    @Test(arguments: based, LatestEntry.allCases)
    private func aRemovalOn078OfAnItemItTookGoesAwayEverywhereAndStaysAway(_ list: SyncedListKey, _ latest: LatestEntry) throws {
        for bFirst in [false, true] {
            let rig = try MixedRig(list, latest, "removal, \(bFirst ? "B" : "A") syncs first")
            let want = Set(rig.held[0]).subtracting([list.gone])
            try rig.olderRemoves(list.gone, at: 20)
            try rig.rounds(from: 21, bFirst: bFirst)
            rig.expect(want, "after 0.7.8's removal")
            try rig.expectQuiet(from: 30)
            rig.p.b.edit(at: pt(40)) { list.remove(&$0, rig.second) }
            rig.p.b.sync(at: pt(40.5))
            try rig.rounds(from: 41, bFirst: bFirst)
            rig.expect(want.subtracting([rig.second]), "after a later change on a newer Mac")
            try rig.expectQuiet(from: 50)
        }
    }

    @Test(arguments: SecondRemoval.all)
    private func aSecondRemovalOn078RightAfterTheFirstGoesAwayToo(_ removal: SecondRemoval) throws {
        let list = removal.list
        let rig = try MixedRig(list, .change, "second removal, \(removal.between.rawValue)")
        let others = Set(rig.held[0]).subtracting([list.gone, rig.second])
        try rig.olderRemoves(list.gone, at: 20)
        switch removal.between {
        case .nobodySyncs: break
        case .newerMacsSync: for (index, mac) in rig.newer.enumerated() { mac.sync(at: pt(21 + Double(index))) }
        case .everyMacSyncs: try rig.rounds(from: 21, count: 2)
        }
        try rig.olderRemoves(rig.second, at: 24)
        try rig.rounds(from: 25)
        if removal.mayComeBack {
            for item in others.sorted() { rig.expectKept(item, "after both removals") }
        } else {
            rig.expectGone(rig.second, "the second removal")
        }
        if list.mergedOnJoin { rig.expectGone(list.gone, "the first removal") }
        for item in [list.start[0], list.x] { rig.expectKept(item, "after both removals") }
        try rig.expectQuiet(from: 40)
    }

    @Test(arguments: SyncedListKey.all, [LatestEntry.join, .change])
    private func anItemAddedSinceTheEntry078LastTookStaysWhenItUploadsARemoval(_ list: SyncedListKey, _ latest: LatestEntry) throws {
        let rig = try MixedRig(list, latest, "unseen addition")
        rig.p.a.edit(at: pt(19.2)) { list.add(&$0, list.y) }
        rig.p.a.sync(at: pt(19.4))
        rig.p.b.sync(at: pt(19.6))
        try #require(rig.p.both(list.y), "setup \(rig.what): \(rig.held)")
        try rig.olderRemoves(list.gone, at: 20)
        try rig.rounds(from: 21)
        for item in [list.start[0], rig.second, list.y] { rig.expectKept(item, "after 0.7.8's upload over it") }
        try rig.expectQuiet(from: 30)
    }

    @Test(arguments: SyncedListKey.all, [false, true])
    private func anItemAddedBetweenTwoRemovalsOn078Stays(_ list: SyncedListKey, _ olderTookTheMerge: Bool) throws {
        let rig = try MixedRig(list, .change, "addition between removals, 0.7.8 \(olderTookTheMerge ? "took" : "missed") the merge")
        try rig.olderRemoves(list.gone, at: 20)
        rig.p.a.sync(at: pt(21))
        if olderTookTheMerge { try rig.old.sync(at: pt(21.5)) }
        rig.p.a.edit(at: pt(22)) { list.add(&$0, list.y) }
        rig.p.a.sync(at: pt(22.5))
        rig.p.b.sync(at: pt(23))
        try #require(rig.p.both(list.y), "setup \(rig.what): \(rig.held)")
        try rig.olderRemoves(rig.second, at: 24)
        try rig.rounds(from: 25)
        for item in [list.start[0], list.x, list.y] { rig.expectKept(item, "after the second removal") }
        try rig.expectQuiet(from: 40)
    }

    @Test(arguments: edited, EditTime.allCases)
    private func anEditOnTheNewerMacAndARemovalOn078GoByTheLaterOne(_ item: EditableItem, _ time: EditTime) throws {
        for bFirst in [false, true] {
            let rig = try MixedRig(item.list, .change, "edit \(time.rawValue), \(bFirst ? "B" : "A") syncs first")
            let edit = { rig.p.a.edit(at: pt(time.minute)) { item.set(&$0, item.name, item.saved) } }
            if time != .laterOffline { edit() }
            if time == .earlierAndSeen { try rig.rounds(from: 18, count: 1) }
            if time == .laterAndUpFirst { rig.p.a.sync(at: pt(21.2)) }
            rig.old.edit(at: pt(20)) { item.list.remove(&$0, item.list.key == ICloudSync.commandsKey ? item.name : item.read($0, item.name) ?? "") }
            try rig.old.sync(at: pt(time == .laterAndUpFirst ? 21.5 : 20.5))
            if time == .laterOffline { edit() }
            try rig.rounds(from: 22, bFirst: bFirst)
            let want = time.wins ? item.saved : nil
            let versions = rig.configs.map { item.read($0, item.name) }
            expectProbe(versions.allSatisfy { $0 == want }, "\(rig.what): every Mac holds \(want ?? "nothing") (\(versions))")
            try rig.expectQuiet(from: 40)
        }
    }

    @Test(arguments: unicodeLists, TwoForms.all)
    private func aWordInTwoUnicodeFormsIsRemovedAndAddedAgainAsOneWord(_ list: SyncedListKey, _ word: TwoForms) throws {
        for run in 0..<8 {
            let (firstMacRemoves, addedApart, addedForm) = (run & 1 == 0, run & 2 == 0, word.forms[run / 4])
            let w = ProbeWorld()
            let drive = w.drive("two-forms")
            let macs = word.forms.enumerated().map { index, form in
                ProbeMac("form-\(index)", in: w, drive: drive) { config in
                    list.prepare(&config)
                    list.add(&config, list.start[0])
                    if !addedApart { list.add(&config, form) }
                }
            }
            SyncDriveText.rounds(macs, from: 1, count: 2)
            if addedApart {
                for (index, mac) in macs.enumerated() { mac.edit(at: pt(6 + Double(index))) { list.add(&$0, word.forms[index]) } }
                SyncDriveText.rounds(macs, from: 8, count: 1)
            }
            let held = macs.map { mac in list.items(mac.config).filter { $0 == word.forms[0] }.map { Array($0.unicodeScalars) } }
            try #require(held == word.forms.map { [Array($0.unicodeScalars)] }, "setup: each Mac holds its own form (\(held))")
            let (remover, other) = firstMacRemoves ? (macs[0], macs[1]) : (macs[1], macs[0])
            let what = "\(list.key), \(word.testDescription), \(addedApart ? "added apart" : "joined"), removed on \(remover.name), "
                + "added as \(addedForm.unicodeScalars.count) scalars"
            func holding() -> [Int] { macs.map { mac in list.items(mac.config).filter { $0 == word.forms[0] }.count } }
            remover.edit(at: pt(10)) { list.remove(&$0, word.forms[0]) }
            SyncDriveText.rounds([remover, other], from: 11)
            expectProbe(holding() == [0, 0], "\(what): gone on both (\(holding()))")
            SyncDriveText.expectQuietAndEqual(list, macs, at: 30, "\(what), removed")
            other.edit(at: pt(40)) { config in
                list.remove(&config, word.forms[0])
                list.add(&config, addedForm)
            }
            SyncDriveText.rounds([other, remover], from: 41)
            expectProbe(holding() == [1, 1], "\(what): back once on both (\(holding()))")
            SyncDriveText.expectQuietAndEqual(list, macs, at: 60, "\(what), added again")
        }
    }
}
