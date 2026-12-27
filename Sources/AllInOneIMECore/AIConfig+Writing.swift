import Foundation

extension AIConfig {
    public static func writing(
        _ config: Config, from old: Config, keys: Set<String>, at url: URL, wholly: Set<[String]> = [],
        renamed: [String: [String: String]] = [:], readFrom source: SystemFileOps.LinkTarget? = nil
    ) throws {
        fileLock.lock(); defer { fileLock.unlock() }
        guard source?.found == true || FileManager.default.fileExists(atPath: url.path) else {
            return try config.write(readFrom: source, to: url)
        }
        try writing(
            encoded(config), from: encoded(old), keys: keys.union(wholly.compactMap(\.first)), at: url, wholly: wholly,
            renamed: renamed, readFrom: source)
    }

    static func writing(
        _ values: [String: JSONValue], from before: [String: JSONValue], keys: Set<String>, at url: URL,
        wholly: Set<[String]> = [], renamed: [String: [String: String]] = [:],
        readFrom source: SystemFileOps.LinkTarget? = nil
    ) throws {
        guard !keys.isEmpty else { return }
        try patchingFile(at: url, readFrom: source) { file in
            let written = keys.union(keys.flatMap { companions[$0] ?? [] })
            for key in written where key != ICloudSync.marksKey {
                file[key] = merged(file: file[key], old: before[key], new: values[key], at: [key], wholly: wholly, renamed: renamed)
            }
            following(&file, written: written, from: before, values: values)
        }
        guard keys.contains("rememberQuestions") else { return }
        QuestionsSwitchOff.configSaved(url, remember: values["rememberQuestions"] != .bool(false))
    }

    static let itemIdentities = ["customCommands": "name", "extensionSources": "url"]

    static func merged(
        file: JSONValue?, old: JSONValue?, new: JSONValue?, at path: [String] = [],
        wholly: Set<[String]> = [], renamed: [String: [String: String]] = [:]
    ) -> JSONValue? {
        if let list = syncedList(file: file, old: old, new: new, at: path, wholly: wholly, renamed: renamed) { return list }
        switch (file, new) {
        case let (.object(had)?, .object(newFields)?):
            var fields = wholly.isEmpty ? had : had.filter { newFields[$0.key] != nil || !isWhole(path + [$0.key], in: wholly) }
            let oldFields: [String: JSONValue]
            if case let .object(known)? = old { oldFields = known } else { oldFields = [:] }
            for key in Set(newFields.keys).union(oldFields.keys) where newFields[key] != oldFields[key] {
                fields[key] = merged(file: fields[key], old: oldFields[key], new: newFields[key], at: path + [key], wholly: wholly)
            }
            return .object(fields)
        case (.object?, nil)
        where old == nil && wholly.contains(where: { $0.count > path.count && isWhole(Array($0.prefix(path.count)), in: [path]) }):
            let left = merged(file: file, old: .object([:]), new: .object([:]), at: path, wholly: wholly)
            return left == .object([:]) ? nil : left
        case (.object?, nil):
            guard case .object? = old, !isWhole(path, in: wholly) else { return nil }
            let left = merged(file: file, old: old, new: .object([:]), at: path, wholly: wholly)
            return left == .object([:]) ? nil : left
        case (nil, .object?) where path.count > 1:
            guard case .object? = old else { return new }
            let changed = merged(file: .object([:]), old: old, new: new, at: path, wholly: wholly)
            return changed == .object([:]) ? nil : changed
        case let (.array(had)?, .array(items)?):
            guard path.count == 1, let identity = itemIdentities[path[0]] else { return new }
            let oldItems: [JSONValue]
            if case let .array(known)? = old { oldItems = known } else { oldItems = [] }
            return .array(
                mergedItems(
                    file: had, old: oldItems, new: items, by: identity, at: path, wholly: wholly,
                    renamed: renamed[path[0]] ?? [:]))
        default:
            return new
        }
    }

    static func syncedList(
        file: JSONValue?, old: JSONValue?, new: JSONValue?, at path: [String],
        wholly: Set<[String]>, renamed: [String: [String: String]]
    ) -> JSONValue?? {
        let key = path.joined(separator: ".")
        guard ICloudSync.listItemKey(key) != nil else { return nil }
        var (old, new) = (old, new)
        if path.count == 1, let identity = itemIdentities[key], case let .array(had)? = file, case let .array(oldItems)? = old,
            case let .array(items)? = new
        {
            new = .array(
                mergedItems(
                    file: had, old: oldItems, new: items, by: identity, at: path, wholly: wholly,
                    renamed: renamed[key] ?? [:]))
            old = .array(asTheFileHas(oldItems, file: had, by: identity))
        }
        return ICloudSync.writersList(file: file, old: old, new: new, key: key, wholeOnReorder: key == ICloudSync.commandsKey, newer: new)
    }

    static func asTheFileHas(_ items: [JSONValue], file: [JSONValue], by identity: String) -> [JSONValue] {
        func id(_ item: JSONValue) -> JSONValue? {
            guard case let .object(fields) = item else { return nil }
            return fields[identity]
        }
        let inFile = matched(items, items.map(id), in: file, file.map(id))
        let copy = items.indices.map { i -> JSONValue? in
            guard let k = inFile[i], has(file[k], items[i]) else { return nil }
            return file[k]
        }
        if items.count == file.count, !copy.contains(nil) { return file }
        return items.indices.map { copy[$0] ?? items[$0] }
    }

    static func isWhole(_ path: [String], in wholly: Set<[String]>) -> Bool {
        wholly.contains { $0.count == path.count && zip($0, path).allSatisfy { $0.caseInsensitiveCompare($1) == .orderedSame } }
    }

    static func mergedItems(
        file: [JSONValue], old: [JSONValue], new: [JSONValue], by identity: String,
        at path: [String], wholly: Set<[String]> = [], renamed: [String: String] = [:]
    ) -> [JSONValue] {
        func id(_ item: JSONValue) -> JSONValue? {
            guard case let .object(fields) = item else { return nil }
            return fields[identity]
        }
        let was = new.map { item -> JSONValue? in
            guard case let .string(name)? = id(item), let before = renamed[name] else { return id(item) }
            return .string(before)
        }
        let inOld = matched(new, was, in: old, old.map(id)), inFile = matched(old, old.map(id), in: file, file.map(id))
        return new.indices.map { i in
            guard let j = inOld[i], let k = inFile[j] else { return new[i] }
            return merged(file: file[k], old: old[j], new: new[i], at: path + ["[\(i)]"], wholly: wholly) ?? new[i]
        }
    }

    static func matched(_ items: [JSONValue], _ ids: [JSONValue?], in had: [JSONValue], _ hadIDs: [JSONValue?]) -> [Int?] {
        var left = hadIDs.indices.reduce(into: [JSONValue: [Int]]()) { out, j in if let key = hadIDs[j] { out[key, default: []].append(j) }
        }
        var pairs = [Int?](repeating: nil, count: items.count)
        for pass in 0..<3 {
            for i in items.indices where pairs[i] == nil {
                guard let key = ids[i], let free = left[key],
                    let j = free.first(where: { pass == 2 || (pass == 0 ? had[$0] == items[i] : has(had[$0], items[i])) })
                else { continue }
                pairs[i] = j
                left[key] = free.filter { $0 != j }
            }
        }
        return pairs
    }

    static func has(_ item: JSONValue, _ fields: JSONValue) -> Bool {
        guard case let .object(had) = item, case let .object(wanted) = fields else { return item == fields }
        return wanted.allSatisfy { had[$0.key] == $0.value }
    }
}
