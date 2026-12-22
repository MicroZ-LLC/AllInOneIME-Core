import Foundation

extension ICloudSync {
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
                           wholeOnReorder: Bool = false, fileWins: @escaping (String) -> Bool = { _ in false }) -> AIConfig.JSONValue? {
        guard let itemKey = listItemKey(key), case let .array(fileItems)? = file, case let .array(oldItems)? = old,
              case let .array(newItems)? = new else { return nil }
        if newItems == oldItems { return file }
        if fileItems == oldItems { return new }
        let change = ListChange(file: fileItems, old: oldItems, new: newItems, itemKey: itemKey, fileWins: fileWins)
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

}

private struct ListChange {
    typealias Item = AIConfig.JSONValue
    let file: [Item], new: [Item]
    let fileWins: (String) -> Bool
    let fileIDs: [String], oldIDs: [String], newIDs: [String]
    let inFile: [String: Item], inOld: [String: Item], inNew: [String: Item]

    init(file: [Item], old: [Item], new: [Item], itemKey: (Item) -> String?, fileWins: @escaping (String) -> Bool) {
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
        let had = Set(oldIDs)
        var seen = Set<String>()
        let shared = newIDs.filter { had.contains($0) && seen.insert($0).inserted }
        seen = []
        return shared != oldIDs.filter { inNew[$0] != nil && seen.insert($0).inserted }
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
