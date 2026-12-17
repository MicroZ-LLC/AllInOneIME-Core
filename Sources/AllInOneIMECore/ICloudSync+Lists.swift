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
    /// items it had of `old`, `new`'s, with `file`'s own items after the one they follow in `file`. Items told apart as
    /// the same, twice in `new` (or in `file` while `new`'s order is used), count once. A list only one side changed is
    /// that side's whole, and so is `new` when `file` only holds `old`'s items in another order and `wholeOnReorder` (a
    /// writer of the config file). Applied twice, the same change adds nothing. Nil when `key` isn't a synced list or a
    /// value isn't a list (a type changed, a corrupt file): the caller does what it did before.
    static func listMerged(file: AIConfig.JSONValue?, old: AIConfig.JSONValue?, new: AIConfig.JSONValue?, key: String,
                           wholeOnReorder: Bool = false) -> AIConfig.JSONValue? {
        guard let itemKey = listItemKey(key), case let .array(fileItems)? = file, case let .array(oldItems)? = old,
              case let .array(newItems)? = new else { return nil }
        if newItems == oldItems { return file }
        if fileItems == oldItems { return new }
        let change = ListChange(file: fileItems, old: oldItems, new: newItems, itemKey: itemKey)
        // A writer's file holding `old`'s items in another order only (a command this version can't read is put last
        // when the config is written): `new` whole, as before.
        if wholeOnReorder, fileItems.count == oldItems.count, change.inFile == change.inOld { return new }
        return .array(change.reordersOld ? change.inNewOrder() : change.inFileOrder())
    }

    /// In a normal run, a list changed both here (`mine`, from `record`) and in iCloud (`theirs`) since this Mac last
    /// synced it: both changes, merged (`listMerged`: the older of the two lists with the newer's difference from
    /// `record` applied, so that on an item changed on both Macs the newer change wins, as for any value), stamped after
    /// both to go up (`mine` as it is when it is the newer and holds all of iCloud's). Nil when it doesn't apply: not a
    /// list key, no change here, the same value, a record from a join (merged as a join's), or a value that isn't a list
    /// (newest wins, as before). The stamps' order (the Mac id when the times are equal) is the same on every Mac, so any
    /// Mac merges to the same list.
    static func listMerge(_ key: String, mine: Entry, record: Entry, theirs: Entry, mac: String, now: Date) -> Entry? {
        guard listItemKey(key) != nil, !record.stamp.isJoining, mine.value != record.value, theirs.value != mine.value,
              theirs.stamp != mine.stamp else { return nil }
        let (older, newer) = mine.stamp < theirs.stamp ? (mine, theirs) : (theirs, mine)
        guard let value = listMerged(file: older.value, old: record.value, new: newer.value, key: key) else { return nil }
        if value == mine.value, mine.stamp > theirs.stamp { return mine }  // nothing of iCloud's to add: up as it is
        let stamp = Stamp(modified: max(now, newer.stamp.modified.addingTimeInterval(0.001)), by: mac)
        // Made on top of the record (both sides are): on what it is based, as a change made here is (`changeBase`).
        return Entry(value: value, stamp: stamp, base: changeBase(key, record))
    }
}

extension ICloudSync.Plan {
    /// A list changed both here (`mine`) and in iCloud (`theirs`), merged (`ICloudSync.listMerge`): iCloud's taken when
    /// it holds the result, this Mac's put up when it does, else the result put in and up (`ICloudSyncEngine`).
    mutating func mergeList(_ key: String, _ merged: ICloudSync.Entry, mine: ICloudSync.Entry, theirs: ICloudSync.Entry) {
        if merged.value == theirs.value {
            (entries[key], incoming[key], kept[key]) = (theirs, theirs, mine)
        } else if merged.value == mine.value {
            (entries[key], outgoing[key]) = (merged, merged)
        } else {
            (merges[key], kept[key], listMerged[key]) = (theirs, mine, merged)
        }
    }
}

extension AIConfig {
    /// The new value of a key over what the file holds: objects field by field, at every depth, with only the fields that
    /// changed from `old` to `new` written (one `new` has with another value takes it, one `old` had and `new` doesn't
    /// goes); a field the writer left as it was keeps the file's value, and so does one neither knows. A synced list
    /// (`key`, the path of the field: "redaction.customWords") takes only what changed from `old` to `new`
    /// (`ICloudSync.listMerged`): an item another writer (a sync run, Settings) added or removed meanwhile stays so.
    /// Anything else is `new`'s.
    static func merged(file: JSONValue?, old: JSONValue?, new: JSONValue?, key: String) -> JSONValue? {
        if let list = ICloudSync.listMerged(file: file, old: old, new: new, key: key, wholeOnReorder: true) { return list }
        guard case let .object(newFields)? = new, case var .object(fields)? = file else { return new }
        let oldFields: [String: JSONValue]
        if case let .object(known)? = old { oldFields = known } else { oldFields = [:] }
        for name in Set(newFields.keys).union(oldFields.keys) where newFields[name] != oldFields[name] {
            fields[name] = newFields[name].flatMap { merged(file: fields[name], old: oldFields[name], new: $0, key: key + "." + name) }
        }
        return .object(fields)
    }
}

/// A synced list's change from `old` to `new`, applied to `file` (`ICloudSync.listMerged`): each list's items by their
/// identity (the first of each, for the identity's value), in dictionaries, so that a merge of thousands of words is
/// linear.
private struct ListChange {
    typealias Item = AIConfig.JSONValue
    let file: [Item], new: [Item]
    let fileIDs: [String], oldIDs: [String], newIDs: [String]
    let inFile: [String: Item], inOld: [String: Item], inNew: [String: Item]

    init(file: [Item], old: [Item], new: [Item], itemKey: (Item) -> String?) {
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
        (self.file, self.new) = (file, new)
        (fileIDs, oldIDs, newIDs) = (file.map(id), old.map(id), new.map(id))
        (inFile, inOld, inNew) = (firsts(fileIDs, file), firsts(oldIDs, old), firsts(newIDs, new))
    }

    /// A file item stays unless `new` removed it and the file has it as `old` had it (an edit is never lost).
    func kept(_ i: String, _ item: Item) -> Bool { !(inNew[i] == nil && inOld[i] == item) }

    /// `new`'s version where it added or changed the item, else the file's.
    func value(_ i: String, _ item: Item) -> Item {
        if let mine = inNew[i], mine != inOld[i] { return mine }
        return item
    }

    /// Brought in from `new`: an item the file lacks that `new` added, or changed (while the file removed it).
    func brought(_ i: String) -> Bool { inFile[i] == nil && inNew[i] != nil && inNew[i] != inOld[i] }

    /// Whether `new` holds the items it kept of `old` in another order than `old`'s.
    var reordersOld: Bool {
        var seen = Set<String>()
        let shared = newIDs.filter { inOld[$0] != nil && seen.insert($0).inserted }
        seen = []
        return shared != oldIDs.filter { inNew[$0] != nil && seen.insert($0).inserted }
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
