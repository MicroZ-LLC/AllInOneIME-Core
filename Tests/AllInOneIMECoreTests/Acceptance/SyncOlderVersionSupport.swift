import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

final class OlderMac {
    typealias Entry = ICloudSync.Entry

    static let keysWithABase: Set<String> = [ICloudSync.commandsKey, ICloudSync.hiddenWordsKey, ICloudSync.englishWordsKey,
                                             ICloudSync.addedEnglishWordsKey, ICloudSync.removedCandidatesKey]
    static let id = "mac-on-0.7.8"

    private(set) var settingsURL: URL
    private(set) var config = Config.default
    private var records: [String: Entry] = [:]
    private var editedAt: Date?

    init(_ list: SyncedListKey, drive: URL) {
        settingsURL = SyncDriveText.settingsURL(drive)
        config.iCloudSync.enabled = true
        list.prepare(&config)
    }

    func use(drive: URL) { settingsURL = SyncDriveText.settingsURL(drive) }

    func edit(at date: Date, _ change: (inout Config) -> Void) {
        change(&config)
        config = try! JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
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

enum LatestEntry: String, CaseIterable, Sendable {
    case join, change, changeOnTop, merge, joinMerge, removal, changeAfterAnOlderOne
}

struct MixedRig {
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

    var unheld: String { [list.y, list.own].first { !held[0].contains($0) } ?? "" }

    mutating func join(at minute: Double) throws {
        newer.append(p.third("older-late-C"))
        try rounds(from: minute)
        let lists = held.map(Set.init)
        try #require(lists.allSatisfy { $0 == lists[0] && $0.isSuperset(of: list.start) }, "setup \(what): a third Mac joined (\(held))")
    }

    var configs: [Config] { newer.map(\.config) + [old.config] }
    var held: [[String]] { configs.map(list.items) }

    func olderRemoves(_ item: String, at minute: Double) throws {
        try #require(list.items(old.config).contains(item), "setup \(what): 0.7.8 holds \(item) (\(held))")
        try olderEdits(at: minute) { list.remove(&$0, item) }
    }

    func olderEdits(at minute: Double, _ change: (inout Config) -> Void) throws {
        old.edit(at: pt(minute), change)
        let uploaded = try old.sync(at: pt(minute + 0.5))
        try #require(uploaded.contains(list.key), "setup \(what): 0.7.8 put its change up (\(uploaded))")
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
