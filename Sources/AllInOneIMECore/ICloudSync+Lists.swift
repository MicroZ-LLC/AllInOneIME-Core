import Foundation

extension ICloudSync {
    // MARK: - Merging collections

    /// Custom commands merged: iCloud's (`theirs`), then this Mac's whose name iCloud's lack; on a name in both, iCloud's.
    /// The names of this Mac's commands that iCloud's replaced (they differed).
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

    /// Hidden words merged: iCloud's, then this Mac's that iCloud's lack, as they are matched (`key`: ignoring case; the
    /// English words added by their letters, `EnglishWords.key`; the candidates removed by their whole text, as shown).
    public static func mergedWords(_ theirs: AIConfig.JSONValue, _ mine: AIConfig.JSONValue,
                                   key: (String) -> String = { $0.lowercased() }) -> AIConfig.JSONValue {
        let icloud = theirs.strings ?? [], local = mine.strings ?? []
        var seen = Set(icloud.map(key))
        return .array((icloud + local.filter { seen.insert(key($0)).inserted }).map { .string($0) })
    }

    /// English words merged: iCloud's, then this Mac's that iCloud's lack, by their letters (`EnglishWords.key`: "Hugging
    /// Face" is "HuggingFace"), within `EnglishWords.maxWords`. Over it, words learned give way before those added
    /// (`added`, both Macs'), this Mac's before iCloud's, the oldest first: the other Macs' next merge then finds all of
    /// theirs in iCloud's, and settles.
    public static func mergedEnglishWords(_ theirs: AIConfig.JSONValue, _ mine: AIConfig.JSONValue, added: [String]) -> AIConfig.JSONValue {
        let icloud = theirs.strings ?? []
        var seen = Set(icloud.map(EnglishWords.key))
        let lacking = (mine.strings ?? []).filter { seen.insert(EnglishWords.key($0)).inserted }
        let user = Set(added.map(EnglishWords.key))
        var excess = icloud.count + lacking.count - EnglishWords.maxWords
        // Which of each part go: this Mac's first, then iCloud's.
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

    /// Whether the English words `after` hold a word (by its letters) that `before` lacks.
    static func addsWords(_ after: AIConfig.JSONValue?, to before: AIConfig.JSONValue?) -> Bool {
        let had = Set((before?.strings ?? []).map(EnglishWords.key))
        return (after?.strings ?? []).contains { !had.contains(EnglishWords.key($0)) }
    }

    /// A jargon list merged: iCloud's text, then this Mac's lines that iCloud's lacks (each once, spaces at the ends aside).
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

    /// A jargon file changed here while iCloud's list changed too (`ICloudSyncEngine.takeJargon`): what iCloud's
    /// changed from `old` to `new`, applied to `file` line by line (`listMerged`: a line either side added is there, one
    /// either side removed is gone unless the other side edited it), a line told apart by its text without the spaces,
    /// the BOM or the line break at its ends. On bytes, never as Swift strings (an NFC and an NFD line are two lines):
    /// the lines kept are `file`'s bytes as they are, those iCloud's added come after them with theirs.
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

    /// The list key `listItemKey` tells a jargon line by (`jargonLines`); not a key of the config nor of iCloud.
    static let jargonLinesKey = "jargon lines"

    /// A jargon file's lines (each with its line break), as list items: `line`, the bytes; `id`, the text without the
    /// spaces, the BOM or the line break at its ends (both base64, so no two lines' bytes are ever taken as one).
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

    // MARK: - Lists: a change applied as its difference

    /// How an item of a synced list is told apart from the others (nil: `key` isn't such a list, and its value is taken
    /// whole, as any other value): a custom command by its name, ignoring case; a hidden word by its text, ignoring case;
    /// an English word (offered or added) by its letters (`EnglishWords.key`); a removed candidate by its whole text; a
    /// language by its code; a fuzzy pinyin pair by its id ("z-zh"). An item it can't tell (no name, not text) is told by
    /// its whole value.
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

    /// The list `file` (as it is now) with what changed from `old` to `new` (the copy a change was made on, and that
    /// change) applied to it, item by item (`listItemKey`), rather than `new` whole: the items `new` added (once: one
    /// `file` has already takes `new`'s version), those it changed (`new`'s version), and those it removed (unless `file`
    /// changed them since `old`: an edit is never lost to a removal). An item `file` removed stays removed unless `new`
    /// changed it. The order is `file`'s, an item added put after the one it follows in `new`; when `new` reordered the
    /// items it had of `order` (the list both sides had in common, `old` unless given: two Macs' merge on the record,
    /// whose common copy leaves out the items either changed, `listMerge`), `new`'s, with `file`'s own items after the
    /// one they follow in `file`. Items told apart as the same, twice in `new` (or in `file` while `new`'s order is
    /// used), count once. A list only one side changed is that side's whole, and so is `new` when `file` only holds
    /// `old`'s items in another order and `wholeOnReorder` (a writer of the custom commands). An item both changed takes
    /// `new`'s version, unless `fileWins` says `file`'s, given what tells the item apart (a run's write over a list
    /// Settings saved during the run: always, the edit saved here is the newer; two Macs' lists: the one changed last,
    /// `listMerge`). Applied twice, the same change adds nothing. Nil when `key` isn't a synced list or a value isn't a
    /// list (a type changed, a corrupt file): the caller does what it did before.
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
        // A writer's file holding `old`'s items in another order only (a command this version can't read is put last
        // when the config is written): `new` whole, as before.
        if wholeOnReorder, fileItems.count == oldItems.count, change.inFile == change.inOld { return new }
        return .array(change.reordersOld ? change.inNewOrder() : change.inFileOrder())
    }

    /// The synced lists config.json leaves out while they are empty (`Config.encode`).
    static let leftOutWhenEmpty: Set<String> = [englishWordsKey, addedEnglishWordsKey, removedCandidatesKey]

    /// A writer's merge of the synced list `key` (`listMerged`, for `AIConfig.merged` and `keepingChanges`), as the
    /// config file holds it: a list it leaves out while empty (`leftOutWhenEmpty`) is an empty one, and the merge is
    /// left out (nil) when it is empty. A list of languages merged past the number the config keeps (two Macs' fifth
    /// output language: six, which every other Mac refuses) is `newer`, the newer change's list whole, as a run does with
    /// two lists merged too long (`ICloudSyncEngine.run`); so are the input languages merged empty. Nil (none at all) when it
    /// isn't a list merge.
    static func writersList(file: AIConfig.JSONValue?, old: AIConfig.JSONValue?, new: AIConfig.JSONValue?, key: String,
                            wholeOnReorder: Bool = false, fileWins: @escaping (String) -> Bool = { _ in false },
                            newer: AIConfig.JSONValue?) -> AIConfig.JSONValue?? {
        let empty = leftOutWhenEmpty.contains(key) ? AIConfig.JSONValue.array([]) : nil
        guard let list = listMerged(file: file ?? empty, old: old ?? empty, new: new ?? empty, key: key,
                                    wholeOnReorder: wholeOnReorder, fileWins: fileWins) else { return nil }
        let limit = ["outputLanguages": AIConfig.maxOutputLanguages, "inputLanguages": Config.maxInputLanguages][key]
        if let limit, Set(list.strings ?? []).count > limit { return .some(newer) }
        // Two removals merged (a sync run's and a stale Settings window's) can empty the input languages, which
        // `Config.load` turns into English: the newer change's list, nonempty, stays.
        if key == "inputLanguages", list.strings?.isEmpty == true, newer?.strings?.isEmpty == false { return .some(newer) }
        return .some(list == empty ? nil : list)
    }

    /// In a normal run, a list changed both here (`mine`, from `record`) and in iCloud (`theirs`) since this Mac last
    /// synced it: both changes, merged (`listMerged`: the older of the two lists with the newer's difference from
    /// `record` applied), stamped after both to go up (`mine` as it is when it is the newer and holds all of iCloud's).
    /// On an item changed on both Macs the change made last wins, by the items' own times (`Entry.time(of:)`: not by
    /// the lists' stamps, which say when a list last changed, any item, or was merged), the newer list's at the same
    /// time; the result carries each item's time along (`itemTimes`). This Mac's change is as old as its file's
    /// (`localEntry`): the only time the file tells. Nil when it doesn't apply: not a
    /// list key, no change here, the same value, a record from a join (merged as a join's), or a value that isn't a list
    /// (newest wins, as before). The stamps' order (the Mac id when the times are equal) is the same on every Mac, so any
    /// Mac merges to the same list. A record from a join is the common copy too (every Mac that joined recorded the
    /// value iCloud held: the first Mac's list put up as it joined, or another Mac's). So is one still provisional
    /// (`isProvisional`: this Mac's own join merge) when iCloud's was changed from it (`theirs.base` is the stamp the
    /// merge went up with: that Mac took it, and both changes were made on the value it recorded); otherwise no other
    /// Mac has seen it, and it is merged again as a join's (`plan`). Nor is iCloud's entry older than the record (iCloud
    /// fell back to an older copy of settings.json): it holds no change made since, and this Mac's list, the newer, goes
    /// up as it is. An item put back since to the record's version is a change all the same (`commonItems`).
    static func listMerge(_ key: String, mine: Entry, record: Entry, theirs: Entry, mac: String, now: Date) -> Entry? {
        let common = !record.isProvisional(on: mac) || (theirs.base != nil && theirs.base == record.base)
        guard listItemKey(key) != nil, common, mine.value != record.value, theirs.value != mine.value,
              theirs.stamp != mine.stamp, theirs.stamp >= record.stamp else { return nil }
        let theirs = timedByValue(theirs, on: record, key: key)
        let (older, newer) = mine.stamp < theirs.stamp ? (mine, theirs) : (theirs, mine)
        // The order on the record's whole list: an item either Mac changed, left out of the common copy, still has its place.
        guard let listed = listMerged(file: older.value, old: commonItems(key, record, mine: mine, theirs: theirs), new: newer.value,
                                     key: key, order: record.value, fileWins: { older.time(of: $0) > newer.time(of: $0) }) else { return nil }
        let value = droppingRemoved(listed, key: key, mine: mine, theirs: theirs)
        // Nothing of iCloud's to add: up as it is. Not when a removal of this Mac's won over an edit of iCloud's: this Mac's
        // list then carries it, and has seen iCloud's entry (`seen`), or that Mac would merge its edit back in.
        if listed == mine.value, mine.stamp > theirs.stamp { return mine }
        let stamp = Stamp(modified: max(now, newer.stamp.modified.addingTimeInterval(0.001)), by: mac)
        // Made on top of the record (both sides are): on what it is based, as a change made here is (`changeBase`).
        var merged = Entry(value: value, stamp: stamp, base: changeBase(key, record),
                           itemTimes: itemTimes(key, value, stamp: stamp.modified, from: [mine, theirs]))
        merged.seen = [lineage(key, record), lineage(key, theirs), mine.seen].compactMap { $0 }.max()
        return merged
    }

    /// The record's list (`record`, the common copy of a list merged, `listMerge`) without the items this Mac's change
    /// (`mine`) or iCloud's (`theirs`) holds changed since by its own time (`Entry.time(of:)` later than the record's),
    /// whatever its version there: one put back to the version both Macs had (an edit undone) is a change all the same,
    /// and with no common version, each side's counts as a change of it, the one made last winning (`listMerged`'s
    /// `fileWins`). Only an entry known to name its items' times tells: `theirs` when it does (`listMerge` gives it timed
    /// by value where it doesn't, `timedByValue`), and `mine` always, a change made here by this version (`change`). A
    /// list whose items aren't timed (`itemTimedKeys`: an item is its whole text, never put back) has the record as it is.
    /// An item whose time the record doesn't know (`unknownTime`: carried from a previous version's entry, or a join's)
    /// was last changed when its list was at the latest (`time(of:)`'s bound, the record's stamp): a side that holds it
    /// with a time no later than that (the other Mac's real time for it, from its own record) holds the record's own
    /// version, not a change; one that holds another version changed it whatever its time (`listMerged` tells it from
    /// the record's); one put back since, its time later, changed it.
    static func commonItems(_ key: String, _ record: Entry, mine: Entry, theirs: Entry) -> AIConfig.JSONValue? {
        guard itemTimedKeys.contains(key), let itemKey = listItemKey(key), case let .array(items)? = record.value else { return record.value }
        let timed: [(entry: Entry, holds: Set<String>)] = [(mine, true), (theirs, theirs.itemTimes != nil)].compactMap { entry, known in
            guard known, case let .array(list)? = entry.value else { return nil }
            return (entry, Set(list.compactMap(itemKey)))
        }
        guard !timed.isEmpty else { return record.value }
        var bound = record  // the record, its items of unknown time as old as its list
        bound.itemTimes = record.itemTimes?.filter { $0.value != unknownTime }
        return .array(items.filter { item in
            guard let id = itemKey(item), !id.isEmpty else { return true }
            return !timed.contains { $0.holds.contains(id) && $0.entry.time(of: id) > bound.time(of: id) }
        })
    }

    // MARK: - Lists: when each item was last changed

    /// The synced lists whose items can be changed and still be told apart as the same (`listItemKey`): a custom command
    /// (by its name: its prompt, its program …), a hidden word (its case), an English word, offered or added (its
    /// case). Their entries carry when each item was last changed (`Entry.itemTimes`); the other lists' items are their
    /// whole text, only ever added or removed.
    static let itemTimedKeys: Set<String> = [commandsKey, hiddenWordsKey, englishWordsKey, addedEnglishWordsKey]

    /// The time an entry names for an item whose own time isn't known (the joining stamp's, older than any change): one
    /// carried as it was from an entry that names none, a version's before 0.7.9 (its list's stamp says when any of its
    /// items last changed, `itemTimes`), or as old as a join. Another Mac tells by its value whether it changed it
    /// (`timedByValue`).
    static let unknownTime = Date(timeIntervalSince1970: 0)

    /// When each item of `value` (`key`'s list, going up or recorded with `stamp`) was last changed: an item one of
    /// `sources` holds as it is, when it was changed there (the latest, `Entry.time(of:)`; `unknownTime` in a source
    /// that names none); one none holds so (added or changed since), `stamp`, left out (`Entry.time(of:)` gives it).
    /// Empty when there is none to name (written all the same: `Entry.json`); nil when `key` isn't one of
    /// `itemTimedKeys`.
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

    /// `theirs` (iCloud's list, merged on this Mac's `record`: `listMerge`) with each item whose time it doesn't know
    /// (it names none at all, a version's before 0.7.9, or `unknownTime`) timed by its value: held as the record holds
    /// it, not changed since (`unknownTime`); else changed, as old as its list (as before 0.7.9: the newer list's
    /// version of an item both changed wins).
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

    /// The items of the list `value` by what tells them apart (`itemKey`), the first of each.
    private static func firstItems(_ value: AIConfig.JSONValue?, _ itemKey: (AIConfig.JSONValue) -> String?) -> [String: AIConfig.JSONValue] {
        var byID: [String: AIConfig.JSONValue] = [:]
        if case let .array(list)? = value {
            for item in list { if let id = itemKey(item), byID[id] == nil { byID[id] = item } }
        }
        return byID
    }

    /// `value` of `key` as a change made on this Mac on top of `record`, stamped `stamp`: based on what the record
    /// derives from (`changeBase`), each item the record holds as it is as old as it is there, and one added or changed
    /// as old as the change (`itemTimes`), or as it is in `waited` (the change as a run that couldn't reach iCloud found
    /// it, `State.pending`) when that holds it as it is.
    static func change(_ key: String, _ value: AIConfig.JSONValue?, stamp: Stamp, on record: Entry?, waited: Entry? = nil) -> Entry {
        var entry = Entry(value: value, stamp: stamp, base: changeBase(key, record),
                          itemTimes: itemTimes(key, value, stamp: stamp.modified, from: [record, waited].compactMap { $0 }))
        entry.seen = lineage(key, record)
        entry.removed = removals(key, record: record, value: value, waited: waited, at: nil)
        return entry
    }

    /// `value` of `key`, this Mac's list merged with iCloud's (`theirs`) as on a join (`mergedOnJoin`), going up stamped
    /// `stamp`: based on nothing (each merge starts anew), each item iCloud's holds as it is as old as it is there, so
    /// that an item another Mac changed before the join is still that old after it; one only this Mac had (or changed)
    /// as old as the merge (`itemTimes`).
    static func joinMerge(_ key: String, _ value: AIConfig.JSONValue?, stamp: Stamp, with theirs: Entry) -> Entry {
        Entry(value: value, stamp: stamp, itemTimes: itemTimes(key, value, stamp: stamp.modified, from: [theirs]))
    }
}

extension ICloudSync.Entry {
    /// Whether an item of this merge (of a list that holds `theirs`'s items) is dated later than `theirs` dates it.
    func advances(_ theirs: ICloudSync.Entry) -> Bool {
        itemTimes?.contains { $0.value > theirs.time(of: $0.key) } ?? false
    }

    /// A record of this Mac's own join merge, not yet carried by iCloud (`ICloudSyncEngine.run`: recorded with this
    /// Mac's joining stamp, its `base` the real stamp it went up with). Not a list this Mac put up as it joined (`base`
    /// its joining stamp itself, or none) nor one taken from another Mac: those are what every Mac recorded.
    func isProvisional(on mac: String) -> Bool {
        stamp == .joining(mac) && base.map { $0 != stamp } ?? false
    }

    /// This entry (this Mac's join merge, going up) as this Mac records it while it is provisional: its joining stamp,
    /// based on the stamp it goes up with, its items' times as they go up (`time(of:)`: a change made on top of it keeps
    /// them).
    func provisional(on mac: String) -> ICloudSync.Entry {
        ICloudSync.Entry(value: value, stamp: .joining(mac), base: stamp, itemTimes: itemTimes)
    }
}

extension ICloudSync.Plan {
    /// A list changed both here (`mine`) and in iCloud (`theirs`), merged (`ICloudSync.listMerge`): iCloud's taken when
    /// it holds the result, this Mac's put up when it does, else the result put in and up (`ICloudSyncEngine`). iCloud's
    /// own list with an item time the merge advanced (an identical edit made later here) is such a result too: the time
    /// goes up, or a third Mac's older edit of the item would win over it.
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

/// A synced list's change from `old` to `new`, applied to `file` (`ICloudSync.listMerged`): each list's items by their
/// identity (the first of each, for the identity's value), in dictionaries, so that a merge of thousands of words is
/// linear.
private struct ListChange {
    typealias Item = AIConfig.JSONValue
    let file: [Item], new: [Item]
    /// Whether an item both changed keeps the file's version, given what tells it apart (`ICloudSync.listMerged`).
    let fileWins: (String) -> Bool
    let fileIDs: [String], oldIDs: [String], newIDs: [String]
    let inFile: [String: Item], inOld: [String: Item], inNew: [String: Item]
    /// What tells apart the items of the list whose order `new` may have changed (`reordersOld`).
    let orderIDs: [String]

    init(file: [Item], old: [Item], new: [Item], order: [Item], itemKey: (Item) -> String?, fileWins: @escaping (String) -> Bool) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // An item with no identity of its own (no name, no letters) is told by its whole value.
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

    /// A file item stays unless `new` removed it and the file has it as `old` had it (an edit is never lost).
    func kept(_ i: String, _ item: Item) -> Bool { !(inNew[i] == nil && inOld[i] == item) }

    /// `new`'s version where it added or changed the item (unless the file changed it too and `fileWins` for it; an item
    /// told by its whole value is the same on both sides), else the file's.
    func value(_ i: String, _ item: Item) -> Item {
        if let mine = inNew[i], mine != inOld[i], !(item != inOld[i] && i.hasPrefix("k") && fileWins(String(i.dropFirst()))) {
            return mine
        }
        return item
    }

    /// Brought in from `new`: an item the file lacks that `new` added, or changed (while the file removed it).
    func brought(_ i: String) -> Bool { inFile[i] == nil && inNew[i] != nil && inNew[i] != inOld[i] }

    /// Whether `new` holds the items it kept of the common list (`orderIDs`: `old`'s, or the list `old` was taken from)
    /// in another order than that list's.
    var reordersOld: Bool {
        let had = Set(orderIDs)
        var seen = Set<String>()
        let shared = newIDs.filter { had.contains($0) && seen.insert($0).inserted }
        seen = []
        return shared != orderIDs.filter { inNew[$0] != nil && seen.insert($0).inserted }
    }

    /// The file's order (an item twice there stays twice), each item `new` brings after the one it follows in `new`.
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
                out.append(item)  // twice in the file: the second as it is
                continue
            }
            out.append(value(i, item))
            out += after[i] ?? []
        }
        return out
    }

    /// `new`'s order (it reordered), each item only the file has after the one it follows in the file.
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
