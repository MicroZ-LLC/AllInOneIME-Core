import Foundation

extension ICloudSync {

    public static func mergedCommands(_ theirs: AIConfig.JSONValue, _ mine: AIConfig.JSONValue) -> (value: AIConfig.JSONValue, replaced: [String]) {
        guard case let .array(icloud) = theirs, case let .array(local) = mine else { return (theirs, []) }
        func name(_ command: AIConfig.JSONValue) -> String? {
            if case let .object(fields) = command, case let .string(name)? = fields["name"] { return name.lowercased() }
            return nil
        }
        var out = icloud
        var names = Set(icloud.compactMap(name))
        var replaced: [String] = []
        for command in local {
            guard let key = name(command) else { continue }
            if names.insert(key).inserted {
                out.append(command)
            } else if !icloud.contains(command) {
                replaced.append(key)
            }
        }
        return (.array(out), replaced)
    }

    public static func mergedWords(_ theirs: AIConfig.JSONValue, _ mine: AIConfig.JSONValue,
                                   key: (String) -> String = { $0.lowercased() }) -> AIConfig.JSONValue {
        let icloud = theirs.strings ?? [], local = mine.strings ?? []
        var seen = Set(icloud.map(key))
        return .array((icloud + local.filter { seen.insert(key($0)).inserted }).map { .string($0) })
    }

    public static func mergedEnglishWords(_ theirs: AIConfig.JSONValue, _ mine: AIConfig.JSONValue, added: [String]) -> AIConfig.JSONValue {
        let icloud = theirs.strings ?? []
        var seen = Set(icloud.map(EnglishWords.key))
        let lacking = (mine.strings ?? []).filter { seen.insert(EnglishWords.key($0)).inserted }
        let user = Set(added.map(EnglishWords.key))
        var excess = icloud.count + lacking.count - EnglishWords.maxWords
        var gone: [Set<Int>] = [[], []]
        for addedOnes in [false, true] {
            for (part, words) in [lacking, icloud].enumerated() {
                for (i, word) in words.enumerated() where excess > 0 && user.contains(EnglishWords.key(word)) == addedOnes {
                    gone[part].insert(i)
                    excess -= 1
                }
            }
        }
        let kept = icloud.indices.filter { !gone[1].contains($0) }.map { icloud[$0] }
            + lacking.indices.filter { !gone[0].contains($0) }.map { lacking[$0] }
        return .array(kept.map { .string($0) })
    }

    static func addsWords(_ after: AIConfig.JSONValue?, to before: AIConfig.JSONValue?) -> Bool {
        let had = Set((before?.strings ?? []).map(EnglishWords.key))
        return (after?.strings ?? []).contains { !had.contains(EnglishWords.key($0)) }
    }

    public static func mergedJargon(_ theirs: String, _ mine: String) -> String {
        var seen = Set(theirs.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) })
        let added = mine.components(separatedBy: .newlines).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && seen.insert(trimmed).inserted
        }
        guard !added.isEmpty else { return theirs }
        let base = theirs.isEmpty || theirs.hasSuffix("\n") ? theirs : theirs + "\n"
        return base + added.joined(separator: "\n") + "\n"
    }

    static func jargonMerged(file: Data, old: Data, new: Data) -> Data {
        let (lines, oldLines, newLines) = (jargonLines(file), jargonLines(old), jargonLines(new))
        guard case let .array(merged)? = listMerged(file: .array(lines), old: .array(oldLines), new: .array(newLines),
                                                    key: jargonLinesKey) else { return file }
        if merged == newLines { return new }
        if merged == lines { return file }
        let here = Set(lines.compactMap(jargonLineID))
        func isHere(_ item: AIConfig.JSONValue) -> Bool { jargonLineID(item).map(here.contains) ?? false }
        var out = Data()
        for item in merged.filter(isHere) + merged.filter({ !isHere($0) }) {
            guard case let .object(fields) = item, case let .string(text)? = fields["line"], let line = Data(base64Encoded: text) else { continue }
            if let last = out.last, last != 0x0A { out.append(0x0A) }
            out.append(line)
        }
        return out
    }

    static let jargonLinesKey = "jargon lines"

    static func jargonLines(_ data: Data) -> [AIConfig.JSONValue] {
        var lines: [Data] = []
        var start = data.startIndex
        while start < data.endIndex {
            let end = data[start...].firstIndex(of: 0x0A).map { $0 + 1 } ?? data.endIndex
            lines.append(Data(data[start..<end]))
            start = end
        }
        let ends = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        return lines.map { line in
            let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: ends)
            return .object(["id": .string(Data(text.utf8).base64EncodedString()), "line": .string(line.base64EncodedString())])
        }
    }

    static func jargonLineID(_ item: AIConfig.JSONValue) -> String? {
        if case let .object(fields) = item, case let .string(id)? = fields["id"] { id } else { nil }
    }

    static func listItemKey(_ key: String) -> ((AIConfig.JSONValue) -> String?)? {
        switch key {
        case commandsKey:
            return { if case let .object(fields) = $0, case let .string(name)? = fields["name"] { name.lowercased() } else { nil } }
        case hiddenWordsKey: return { if case let .string(word) = $0 { word.lowercased() } else { nil } }
        case englishWordsKey, addedEnglishWordsKey: return { if case let .string(word) = $0 { EnglishWords.key(word) } else { nil } }
        case jargonLinesKey: return jargonLineID
        case removedCandidatesKey, "outputLanguages", "inputLanguages", "fuzzyPinyin":
            return { if case let .string(text) = $0 { text } else { nil } }
        default: return nil
        }
    }

    static func listMerged(file: AIConfig.JSONValue?, old: AIConfig.JSONValue?, new: AIConfig.JSONValue?, key: String,
                           order: AIConfig.JSONValue? = nil, wholeOnReorder: Bool = false,
                           fileWins: @escaping (String) -> Bool = { _ in false }) -> AIConfig.JSONValue? {
        guard let itemKey = listItemKey(key), case let .array(fileItems)? = file, case let .array(oldItems)? = old,
              case let .array(newItems)? = new else { return nil }
        if newItems == oldItems { return file }
        if fileItems == oldItems { return new }
        var common = oldItems
        if case let .array(items)? = order { common = items }
        let change = ListChange(file: fileItems, old: oldItems, new: newItems, order: common, itemKey: itemKey, fileWins: fileWins)
        if wholeOnReorder, fileItems.count == oldItems.count, change.inFile == change.inOld { return new }
        return .array(change.reordersOld ? change.inNewOrder() : change.inFileOrder())
    }

    static let leftOutWhenEmpty: Set<String> = [englishWordsKey, addedEnglishWordsKey, removedCandidatesKey]

    static func writersList(file: AIConfig.JSONValue?, old: AIConfig.JSONValue?, new: AIConfig.JSONValue?, key: String,
                            wholeOnReorder: Bool = false, fileWins: @escaping (String) -> Bool = { _ in false },
                            newer: AIConfig.JSONValue?) -> AIConfig.JSONValue?? {
        let empty = leftOutWhenEmpty.contains(key) ? AIConfig.JSONValue.array([]) : nil
        guard let list = listMerged(file: file ?? empty, old: old ?? empty, new: new ?? empty, key: key,
                                    wholeOnReorder: wholeOnReorder, fileWins: fileWins) else { return nil }
        let limit = ["outputLanguages": AIConfig.maxOutputLanguages, "inputLanguages": Config.maxInputLanguages][key]
        if let limit, Set(list.strings ?? []).count > limit { return .some(newer) }
        if key == "inputLanguages", list.strings?.isEmpty == true, newer?.strings?.isEmpty == false { return .some(newer) }
        return .some(list == empty ? nil : list)
    }

    static func listMerge(_ key: String, mine: Entry, record: Entry, theirs: Entry, mac: String, now: Date) -> Entry? {
        let common = !record.isProvisional(on: mac) || (theirs.base != nil && theirs.base == record.base)
        guard listItemKey(key) != nil, common, mine.value != record.value, theirs.value != mine.value,
              theirs.stamp != mine.stamp, theirs.stamp >= record.stamp else { return nil }
        let theirs = timedByValue(theirs, on: record, key: key)
        let (older, newer) = mine.stamp < theirs.stamp ? (mine, theirs) : (theirs, mine)
        guard let listed = listMerged(file: older.value, old: commonItems(key, record, mine: mine, theirs: theirs), new: newer.value,
                                     key: key, order: record.value, fileWins: { older.time(of: $0) > newer.time(of: $0) }) else { return nil }
        let value = droppingRemoved(listed, key: key, mine: mine, theirs: theirs)
        if listed == mine.value, mine.stamp > theirs.stamp { return mine }
        let stamp = Stamp(modified: max(now, newer.stamp.modified.addingTimeInterval(0.001)), by: mac)
        var merged = Entry(value: value, stamp: stamp, base: changeBase(key, record),
                           itemTimes: itemTimes(key, value, stamp: stamp.modified, from: [mine, theirs]))
        merged.seen = seen([lineage(key, record), lineage(key, theirs), mine.seen])
        return merged
    }

    static func commonItems(_ key: String, _ record: Entry, mine: Entry, theirs: Entry) -> AIConfig.JSONValue? {
        guard itemTimedKeys.contains(key), let itemKey = listItemKey(key), case let .array(items)? = record.value else { return record.value }
        let timed: [(entry: Entry, holds: Set<String>)] = [(mine, true), (theirs, theirs.itemTimes != nil)].compactMap { entry, known in
            guard known, case let .array(list)? = entry.value else { return nil }
            return (entry, Set(list.compactMap(itemKey)))
        }
        guard !timed.isEmpty else { return record.value }
        var bound = record
        bound.itemTimes = record.itemTimes?.filter { $0.value != unknownTime }
        return .array(items.filter { item in
            guard let id = itemKey(item), !id.isEmpty else { return true }
            return !timed.contains { $0.holds.contains(id) && $0.entry.time(of: id) > bound.time(of: id) }
        })
    }

    static let itemTimedKeys: Set<String> = [commandsKey, hiddenWordsKey, englishWordsKey, addedEnglishWordsKey]

    static let unknownTime = Date(timeIntervalSince1970: 0)

    static func itemTimes(_ key: String, _ value: AIConfig.JSONValue?, stamp: Date, from sources: [Entry]) -> [String: Date]? {
        guard itemTimedKeys.contains(key), let itemKey = listItemKey(key), case let .array(items)? = value else { return nil }
        let held = sources.map { source in (source, firstItems(source.value, itemKey)) }
        var times: [String: Date] = [:]
        for item in items {
            guard let id = itemKey(item), !id.isEmpty, times[id] == nil,
                  let time = held.filter({ $0.1[id] == item }).map({ $0.0.itemTimes == nil ? unknownTime : $0.0.time(of: id) }).max(),
                  time < stamp else { continue }
            times[id] = time
        }
        return times
    }

    static func timedByValue(_ theirs: Entry, on record: Entry, key: String) -> Entry {
        guard itemTimedKeys.contains(key), let itemKey = listItemKey(key), case let .array(items)? = theirs.value else { return theirs }
        let recorded = firstItems(record.value, itemKey)
        var out = theirs
        out.itemTimes = theirs.itemTimes ?? [:]
        for item in items {
            guard let id = itemKey(item), !id.isEmpty, theirs.itemTimes == nil || theirs.time(of: id) == unknownTime else { continue }
            out.itemTimes?[id] = recorded[id] == item ? unknownTime : nil
        }
        return out
    }

    private static func firstItems(_ value: AIConfig.JSONValue?, _ itemKey: (AIConfig.JSONValue) -> String?) -> [String: AIConfig.JSONValue] {
        var byID: [String: AIConfig.JSONValue] = [:]
        if case let .array(list)? = value {
            for item in list { if let id = itemKey(item), byID[id] == nil { byID[id] = item } }
        }
        return byID
    }

    static func change(_ key: String, _ value: AIConfig.JSONValue?, stamp: Stamp, on record: Entry?, waited: Entry? = nil) -> Entry {
        var entry = Entry(value: value, stamp: stamp, base: changeBase(key, record),
                          itemTimes: itemTimes(key, value, stamp: stamp.modified, from: [record, waited].compactMap { $0 }))
        entry.seen = lineage(key, record)
        entry.removed = removals(key, record: record, value: value, waited: waited, at: nil)
        return entry
    }

    static func joinMerge(_ key: String, _ value: AIConfig.JSONValue?, stamp: Stamp, with theirs: Entry) -> Entry {
        Entry(value: value, stamp: stamp, itemTimes: itemTimes(key, value, stamp: stamp.modified, from: [theirs]))
    }
}

extension ICloudSync.Entry {
    func advances(_ theirs: ICloudSync.Entry) -> Bool {
        itemTimes?.contains { $0.value > theirs.time(of: $0.key) } ?? false
    }

    func isProvisional(on mac: String) -> Bool {
        stamp == .joining(mac) && base.map { $0 != stamp } ?? false
    }

    func provisional(on mac: String) -> ICloudSync.Entry {
        ICloudSync.Entry(value: value, stamp: .joining(mac), base: stamp, itemTimes: itemTimes)
    }
}

extension ICloudSync.Plan {
    mutating func mergeList(_ key: String, _ merged: ICloudSync.Entry, mine: ICloudSync.Entry, theirs: ICloudSync.Entry) {
        if merged.value == theirs.value, !merged.advances(theirs) {
            (entries[key], incoming[key], kept[key]) = (theirs, theirs, mine)
        } else if merged.value == mine.value {
            (entries[key], outgoing[key]) = (merged, merged)
        } else {
            (merges[key], kept[key], listMerged[key]) = (theirs, mine, merged)
        }
    }
}

private struct ListChange {
    typealias Item = AIConfig.JSONValue
    let file: [Item], new: [Item]
    let fileWins: (String) -> Bool
    let fileIDs: [String], oldIDs: [String], newIDs: [String]
    let inFile: [String: Item], inOld: [String: Item], inNew: [String: Item]
    let orderIDs: [String]

    init(file: [Item], old: [Item], new: [Item], order: [Item], itemKey: (Item) -> String?, fileWins: @escaping (String) -> Bool) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func id(_ item: Item) -> String {
            if let key = itemKey(item), !key.isEmpty { return "k" + key }
            return "v" + String(decoding: (try? encoder.encode(item)) ?? Data(), as: UTF8.self)
        }
        func firsts(_ ids: [String], _ items: [Item]) -> [String: Item] {
            var byID: [String: Item] = [:]
            for (i, item) in zip(ids, items) where byID[i] == nil { byID[i] = item }
            return byID
        }
        (self.file, self.new, self.fileWins) = (file, new, fileWins)
        (fileIDs, oldIDs, newIDs) = (file.map(id), old.map(id), new.map(id))
        (inFile, inOld, inNew) = (firsts(fileIDs, file), firsts(oldIDs, old), firsts(newIDs, new))
        orderIDs = order.map(id)
    }

    func kept(_ i: String, _ item: Item) -> Bool { !(inNew[i] == nil && inOld[i] == item) }

    func value(_ i: String, _ item: Item) -> Item {
        if let mine = inNew[i], mine != inOld[i], !(item != inOld[i] && i.hasPrefix("k") && fileWins(String(i.dropFirst()))) {
            return mine
        }
        return item
    }

    func brought(_ i: String) -> Bool { inFile[i] == nil && inNew[i] != nil && inNew[i] != inOld[i] }

    var reordersOld: Bool {
        let had = Set(orderIDs)
        var seen = Set<String>()
        let shared = newIDs.filter { had.contains($0) && seen.insert($0).inserted }
        seen = []
        return shared != orderIDs.filter { inNew[$0] != nil && seen.insert($0).inserted }
    }

    func inFileOrder() -> [Item] {
        var after: [String?: [Item]] = [:]
        var anchor: String?
        var done = Set<String>()
        for (i, item) in zip(newIDs, new) where done.insert(i).inserted {
            if brought(i) {
                after[anchor, default: []].append(item)
            } else if let theirs = inFile[i], kept(i, theirs) {
                anchor = i
            }
        }
        done = []
        var out = after[nil] ?? []
        for (i, item) in zip(fileIDs, file) where kept(i, item) {
            guard done.insert(i).inserted else {
                out.append(item)
                continue
            }
            out.append(value(i, item))
            out += after[i] ?? []
        }
        return out
    }

    func inNewOrder() -> [Item] {
        var after: [String?: [Item]] = [:]
        var anchor: String?
        for (i, item) in zip(fileIDs, file) {
            if inNew[i] != nil {
                anchor = i
            } else if kept(i, item) {
                after[anchor, default: []].append(item)
            }
        }
        var out = after[nil] ?? []
        var done = Set<String>()
        for (i, item) in zip(newIDs, new) where (inFile[i] != nil || brought(i)) && done.insert(i).inserted {
            out.append(inFile[i].map { value(i, $0) } ?? item)
            out += after[i] ?? []
        }
        return out
    }
}
