import Crypto
import Foundation

extension ICloudSync {
    static let itemTimedKeys: Set<String> = [
        commandsKey, hiddenWordsKey, englishWordsKey, addedEnglishWordsKey,
        removedCandidatesKey, "outputLanguages", "inputLanguages", "fuzzyPinyin",
    ]

    static let unknownTime = Date(timeIntervalSince1970: 0)

    static let removalLifetime: TimeInterval = 180 * 86_400

    static let keptRemovals = RemovedCandidates.maxCount

    static func change(_ key: String, _ value: AIConfig.JSONValue?, stamp: Stamp, on record: Entry?, added: Set<String> = []) -> Entry {
        var entry = Entry(value: value, stamp: stamp, base: listBase(key, record))
        guard itemTimedKeys.contains(key) else { return entry }
        let was = ListSide(key, record?.value), now = ListSide(key, value)
        entry.itemTimes = now.times { id, item in
            guard let record, was.items[id] == item else { return stamp.modified }
            return record.itemTimes?[id] == nil ? nil : record.time(of: id)
        }
        if let record {
            let isUntimed = record.removals == nil || now.ids.contains { entry.itemTimes?[$0] == nil }
            entry.untimedModified = record.untimedModified ?? (isUntimed ? record.latestTime : nil)
            entry.olderUploads = record.replacedUploads
        }
        var removals = record?.removals ?? [:]
        let stays: (String) -> Bool = { key == englishWordsKey && added.contains($0) }
        let pushedOut =
            now.ids.count < fullCount(key)
            ? []
            : Set(was.ids.prefix { now.items[$0] == nil || stays($0) }.filter { !stays($0) }.prefix(now.ids.count { was.items[$0] == nil }))
        for id in was.ids where now.items[id] == nil && !pushedOut.contains(id) { removals[removalHash(key, id)] = stamp.modified }
        if !removals.isEmpty {
            for id in now.ids { removals[removalHash(key, id)] = nil }
        }
        entry.removals = removals
        entry.arrivals = record?.arrivals?.filter { now.items[$0.key] != nil || removals[$0.key] != nil }
        entry.parents = record?.line
        let reordered = was.ids.filter { now.items[$0] != nil } != now.ids.filter { was.items[$0] != nil }
        entry.orderModified = reordered ? stamp.modified : record?.orderModified
        return entry
    }

    static func listBase(_ key: String, _ record: Entry?) -> Stamp? {
        itemTimedKeys.contains(key) && record?.stamp.isJoining != true && record?.removals != nil ? nil : changeBase(key, record)
    }

    static func joiningList(_ key: String, _ value: AIConfig.JSONValue, mac: String) -> Entry {
        var entry = Entry(value: value, stamp: .joining(mac), itemTimes: ListSide(key, value).times { _, _ in unknownTime })
        entry.removals = [:]
        return entry
    }

    static func timingOlderChanges(_ theirs: Entry, on record: Entry?, key: String) -> Entry {
        var out = theirs
        if theirs.removals == nil { out.orderModified = theirs.stamp.modified }
        let recorded = ListSide(key, record?.value).items
        let sawAll = theirs.base == record?.stamp || theirs.stamp.by == record?.stamp.by
        let isEarlier = theirs.removals == nil && !sawAll && record.map { theirs.stamp.modified <= $0.untimedUntil } == true
        let known = theirs.base.flatMap { base in record?.parents?.contains(base) == true ? base : nil }
        func inherited(_ id: String) -> Bool {
            guard theirs.removals == nil, !sawAll, let record, let base = theirs.base, base != record.base else { return false }
            guard recorded[id] == nil else { return arrival(of: id, at: knownTime(of: id, in: record), in: record) > base.modified }
            let hash = removalHash(key, id)
            return record.removals?[hash].map { arrival(of: hash, at: $0, in: record) > base.modified } ?? false
        }
        out.itemTimes = ListSide(key, theirs.value).times { id, item in
            if isEarlier, let mine = recorded[id], mine != item, record?.itemTimes?[id] == nil { return unknownTime.addingTimeInterval(-1) }
            return theirs.itemTimes?[id] ?? (recorded[id] == item || inherited(id) ? nil : theirs.time(of: id))
        }
        out.olderUploads = older(theirs, record)
        if theirs.removals != nil, let record, let until = theirs.untimedModified, until > record.untimedUntil {
            let left = Set(ListSide(key, theirs.value).ids)
            for id in recorded.keys where record.itemTimes?[id] == nil && !left.contains(id) {
                let hash = removalHash(key, id)
                out.removals?[hash] = theirs.removals?[hash] ?? until
            }
        }
        if theirs.removals == nil, let record {
            out.arrivals = record.arrivals
            out.parents = sawAll ? record.line : theirs.base.map { [$0] }
            let sawUntil = known?.modified ?? .distantPast
            let left = Set(ListSide(key, theirs.value).ids)
            func saw(_ id: String) -> Bool {
                if record.itemTimes?[id] == nil, record.arrivals?[id] == nil { return theirs.stamp.modified > record.untimedUntil }
                return arrival(of: id, at: knownTime(of: id, in: record), in: record) <= sawUntil
            }
            let removed = recorded.keys.filter { !left.contains($0) && (sawAll || saw($0)) }
            out.removals =
                removed.isEmpty ? nil : Dictionary(removed.map { (removalHash(key, $0), theirs.stamp.modified) }, uniquingKeysWith: max)
        }
        return out
    }

    static func isBehind(_ theirs: Entry, _ record: Entry?) -> Bool {
        guard theirs.removals == nil, let record, theirs.stamp < record.stamp else { return false }
        if theirs.stamp.by == record.stamp.by || theirs.stamp == record.base || record.parents?.contains(theirs.stamp) == true {
            return true
        }
        return record.replacedUploads[theirs.stamp.by].map { theirs.stamp.modified <= $0 } ?? false
    }

    private static func older(_ entries: Entry?...) -> [String: Date] {
        entries.compactMap { $0?.replacedUploads }.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
    }

    static func knownTime(of id: String, in entry: Entry) -> Date {
        entry.itemTimes?[id] == nil ? unknownTime : entry.time(of: id)
    }

    private static func arrival(of id: String, at time: Date, in entry: Entry) -> Date {
        max(entry.arrivals?[id] ?? time, time)
    }

    static func arriving(_ entry: Entry, _ key: String, over cloud: Entry?) -> Entry {
        let now = ListSide(key, entry.value), was = ListSide(key, cloud?.value), at = entry.stamp.modified
        var out = entry, arrivals: [String: Date] = [:]
        for (id, item) in now.items {
            let time = knownTime(of: id, in: entry)
            let known = cloud.map { was.items[id] == item && knownTime(of: id, in: $0) == time } ?? false
            arrivals[id] = known ? cloud?.arrivals?[id] : time == at ? nil : at
        }
        for (hash, time) in entry.removals ?? [:] {
            arrivals[hash] = cloud?.removals?[hash] == time ? cloud?.arrivals?[hash] : time == at ? nil : at
        }
        out.arrivals = arrivals.isEmpty ? nil : arrivals
        out.parents = cloud?.line
        return out
    }

    static func uploadable(_ entry: Entry, now: Date) -> Entry {
        var out = entry
        if entry.removals == nil { (out.untimedModified, out.olderUploads) = (entry.untimedUntil, entry.replacedUploads) }
        out.removals = trimmedRemovals(entry.removals ?? [:], now: now)
        return out
    }

    static func sameList(_ key: String, _ merged: Entry, _ other: Entry, now: Date) -> Bool {
        func removals(_ entry: Entry) -> [String: Date] {
            trimmedRemovals((entry.removals ?? [:]).mapValues { min($0, entry.latestTime) }, now: now)
        }
        return merged.value == other.value && removals(merged) == removals(other)
            && (merged.orderModified ?? unknownTime) == (other.orderModified ?? unknownTime)
            && ListSide(key, merged.value).ids.allSatisfy { knownTime(of: $0, in: merged) == knownTime(of: $0, in: other) }
    }

    static func mergedList(_ key: String, mine: Entry, theirs: Entry, joins: Bool, added: Set<String>, mac: String, now: Date) -> Entry {
        var merge = ListMerge(key, mine: mine, theirs: theirs, joins: joins, now: now)
        merge.trim(to: fullCount(key), keeping: key == englishWordsKey ? added : [])
        let stamp = Stamp(modified: max(now, max(mine.stamp, theirs.stamp).modified.addingTimeInterval(0.001)), by: mac)
        let fits = { problem(key, $0, environment: .init()) == nil }
        if !fits(merge.value), fits(mine.value) {
            let (winner, loser) = mine.stamp > theirs.stamp ? (mine, theirs) : (theirs, mine)
            merge.letWin(winner, over: loser)
        }
        var entry = Entry(value: merge.value, stamp: stamp, itemTimes: merge.times)
        entry.removals = trimmedRemovals(merge.removals, now: now)
        entry.orderModified = merge.orderModified
        (entry.untimedModified, entry.olderUploads) = (merge.untimedBound, older(mine, theirs))
        return entry
    }

    static func replacedNames(_ local: AIConfig.JSONValue?, by result: AIConfig.JSONValue?) -> [String] {
        let here = ListSide(commandsKey, local), there = ListSide(commandsKey, result)
        return here.ids.filter { id in there.items[id].map { $0 != here.items[id] } ?? false }
    }

    static func removalHash(_ key: String, _ id: String) -> String {
        let digits = Array("0123456789abcdef".utf8)
        let hash = SHA256.hash(data: Data(("AllInOneIME sync removal " + key + "\n" + id.precomposedStringWithCanonicalMapping).utf8))
            .prefix(16)
        return String(decoding: hash.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, as: UTF8.self)
    }

    private static func fullCount(_ key: String) -> Int {
        switch key {
        case englishWordsKey: EnglishWords.maxWords
        case removedCandidatesKey: RemovedCandidates.maxCount
        default: .max
        }
    }

    private static func trimmedRemovals(_ removals: [String: Date], now: Date) -> [String: Date] {
        let young = removals.filter { now.timeIntervalSince($0.value) <= removalLifetime }
        guard young.count > keptRemovals else { return young }
        let newest = young.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(keptRemovals)
        return Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }
}

private struct ListSide {
    var ids: [String] = []
    var items: [String: AIConfig.JSONValue] = [:]

    init(_ key: String, _ value: AIConfig.JSONValue?) {
        guard case let .array(list)? = value else { return }
        let itemKey = ICloudSync.listItemKey(key)
        for item in list {
            var id = itemKey?(item) ?? ""
            if id.isEmpty { id = "v" + Self.text(item) }
            guard items[id] == nil else { continue }
            ids.append(id)
            items[id] = item
        }
    }

    func times(_ time: (String, AIConfig.JSONValue) -> Date?) -> [String: Date] {
        items.reduce(into: [:]) { $0[$1.key] = time($1.key, $1.value) }
    }

    static func text(_ item: AIConfig.JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: (try? encoder.encode(item)) ?? Data(), as: UTF8.self)
    }
}

private struct ListMerge {
    typealias Version = (item: AIConfig.JSONValue, time: Date, written: Date?)

    let key: String
    var order: [String] = []
    var items: [String: AIConfig.JSONValue] = [:]
    var times: [String: Date] = [:]
    var removals: [String: Date]
    var orderModified: Date?
    var untimedBound: Date?
    private var places: [String: (inTheirs: Int, position: Int)] = [:]

    var value: AIConfig.JSONValue { .array(order.compactMap { items[$0] }) }

    init(_ key: String, mine: ICloudSync.Entry, theirs: ICloudSync.Entry, joins: Bool, now: Date) {
        self.key = key
        let here = ListSide(key, mine.value), there = ListSide(key, theirs.value)
        removals = [mine, theirs].reduce(into: [:]) { all, entry in
            all.merge((entry.removals ?? [:]).mapValues { min($0, entry.latestTime) }, uniquingKeysWith: max)
        }.filter { now.timeIntervalSince($0.value) <= ICloudSync.removalLifetime }
        for (position, id) in here.ids.enumerated() { places[id] = (0, position) }
        for (position, id) in there.ids.enumerated() { places[id] = (1, position) }
        untimedBound = [(mine, here), (theirs, there)].compactMap { entry, side in
            let isUntimed = entry.removals == nil || side.ids.contains { entry.itemTimes?[$0] == nil }
            return entry.untimedModified ?? (isUntimed ? entry.latestTime : nil)
        }.max()
        for id in places.keys {
            guard let winner = Self.later(Self.version(id, mine, here), Self.version(id, theirs, there)) else { continue }
            (items[id], times[id]) = (winner.item, winner.written)
            guard !removals.isEmpty, let removed = removals[ICloudSync.removalHash(key, id)], removed > winner.time else { continue }
            if joins, here.items[id] != nil {
                times[id] = max(now, removed.addingTimeInterval(0.001))
            } else {
                (items[id], times[id]) = (nil, nil)
            }
        }
        if !removals.isEmpty {
            for id in items.keys { removals[ICloudSync.removalHash(key, id)] = nil }
        }
        let mineLater = (mine.orderModified ?? ICloudSync.unknownTime) > (theirs.orderModified ?? ICloudSync.unknownTime)
        order =
            mine.stamp.isJoining
            ? there.ids.filter { items[$0] != nil } + here.ids.filter { items[$0] != nil && there.items[$0] == nil }
            : Self.ordered(mineLater ? here.ids : there.ids, mineLater ? there.ids : here.ids, kept: items)
        orderModified = [mine.orderModified, theirs.orderModified].compactMap { $0 }.max()
    }

    private static func version(_ id: String, _ entry: ICloudSync.Entry, _ side: ListSide) -> Version? {
        side.items[id].map { item in
            let time = ICloudSync.knownTime(of: id, in: entry)
            return (item, time, entry.itemTimes?[id] == nil ? nil : time)
        }
    }

    private static func later(_ mine: Version?, _ theirs: Version?) -> Version? {
        guard let mine else { return theirs }
        guard let theirs else { return mine }
        if mine.time != theirs.time { return mine.time > theirs.time ? mine : theirs }
        if mine.time == ICloudSync.unknownTime { return theirs }
        return ListSide.text(mine.item) > ListSide.text(theirs.item) ? mine : theirs
    }

    private static func ordered(_ first: [String], _ second: [String], kept: [String: AIConfig.JSONValue]) -> [String] {
        let base = first.filter { kept[$0] != nil }
        let had = Set(base)
        var after: [String?: [String]] = [:]
        var anchor: String?
        for id in second where kept[id] != nil {
            if had.contains(id) { anchor = id } else { after[anchor, default: []].append(id) }
        }
        return (after[nil] ?? []) + base.flatMap { [$0] + (after[$0] ?? []) }
    }

    mutating func trim(to count: Int, keeping added: Set<String>) {
        guard order.count > count else { return }
        func rank(_ id: String) -> [Double] {
            let place = places[id] ?? (0, 0)
            return [
                added.contains(id) ? 1 : 0, (times[id] ?? ICloudSync.unknownTime).timeIntervalSince1970,
                Double(place.inTheirs), Double(place.position),
            ]
        }
        let kept = Set(order.sorted { rank($1).lexicographicallyPrecedes(rank($0)) }.prefix(count))
        order = order.filter(kept.contains)
        (items, times) = (items.filter { kept.contains($0.key) }, times.filter { kept.contains($0.key) })
    }

    mutating func letWin(_ winner: ICloudSync.Entry, over loser: ICloudSync.Entry) {
        let won = ListSide(key, winner.value), lost = ListSide(key, loser.value)
        let events = [winner, loser].flatMap { [$0.latestTime] + Array(($0.itemTimes ?? [:]).values) } + Array(removals.values)
        let after = (events.max() ?? ICloudSync.unknownTime).addingTimeInterval(0.001)
        for id in won.ids {
            let hash = ICloudSync.removalHash(key, id)
            if items[id] != won.items[id] || removals[hash] != nil { times[id] = after }
            (items[id], removals[hash]) = (won.items[id], nil)
        }
        for id in lost.ids where won.items[id] == nil {
            removals[ICloudSync.removalHash(key, id)] = after
            (items[id], times[id]) = (nil, nil)
        }
        (order, orderModified) = (won.ids, after)
    }
}
