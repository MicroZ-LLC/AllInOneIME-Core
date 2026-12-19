import Foundation

// Writing only what changed: a writer's config written into the config file key by key (`writing`), each key merged
// over what the file holds (`merged`), so that what the writer didn't change stays as the file has it.

extension AIConfig {
    /// `config` written into the file at `url` key by key: only `keys` (and their companions) take `config`'s values, a
    /// key `config` no longer writes goes; every other key of the file stays as it was, its text untouched, one this
    /// version doesn't know too. Inside an object-valued key (`appProfiles` per app, `redaction` per field, `openai` …)
    /// only what changed from `old` to `config` is written (`merged`; a synced list item by item): a field written meanwhile
    /// by something else (a Settings window's save over the Assistant's write, or the other way round) and fields this
    /// version doesn't know stay. So do the marks of custom commands awaiting confirmation the writer didn't take away
    /// (`following`: a sync run's of a command it brought since the writer read the file, which its save must not let run
    /// unconfirmed). `old` is the config the writer last read or wrote. A missing file is written whole (`Config.write`):
    /// whether there is one is decided under `fileLock` with the write, so a file another writer of this process made meanwhile
    /// (an English word learned on a fresh install while Settings saves) is patched, never written over.
    /// `wholly`: the paths (`merged`) of objects the writer removed as a whole (Settings' Remove of an app): they go
    /// with what this version doesn't know of them, in every spelling of their key the file has (ignoring case). Their
    /// top-level keys are written even when the encoded copies show no change there (an entry with only unknown fields).
    /// `renamed`: the items the writer renamed (Settings' Save of a command given a new name), by list (`itemIdentities`):
    /// each new identity with the one it had (`mergedItems`). `source`: the file `old` was read from
    /// (`Config.loadFollowingLinks`), when the writer read it so: the save is bound to it (`patchingFile`'s `readFrom`),
    /// and one gone meanwhile isn't written whole but refused. Read from no file there (`found` false: a new user's
    /// settings, an empty profile): a file made there since is patched, in that place only (a profile switched to refuses
    /// it); with still none, the file is made there whole, never over one made meanwhile.
    public static func writing(_ config: Config, from old: Config, keys: Set<String>, at url: URL, wholly: Set<[String]> = [],
                               renamed: [String: [String: String]] = [:], readFrom source: SystemFileOps.LinkTarget? = nil) throws {
        fileLock.lock(); defer { fileLock.unlock() }
        guard source?.found == true || FileManager.default.fileExists(atPath: url.path) else {
            return try config.write(readFrom: source, to: url)
        }
        try writing(encoded(config), from: encoded(old), keys: keys.union(wholly.compactMap(\.first)), at: url, wholly: wholly,
                    renamed: renamed, readFrom: source)
    }

    /// `writing` with the config and the one read before as the file holds them (`encoded`), into a file that exists
    /// (also the iCloud sync's, `ICloudSync.writeConfig`). "Remember recent questions" written: told to a switch-off of it
    /// going on, once written (`QuestionsSwitchOff.configSaved`).
    static func writing(_ values: [String: JSONValue], from before: [String: JSONValue], keys: Set<String>, at url: URL,
                        wholly: Set<[String]> = [], renamed: [String: [String: String]] = [:],
                        readFrom source: SystemFileOps.LinkTarget? = nil) throws {
        guard !keys.isEmpty else { return }
        try patchingFile(at: url, readFrom: source) { file in
            let written = keys.union(keys.flatMap { companions[$0] ?? [] })
            // The marks of the commands awaiting confirmation, as the writer changed them, once the commands are written
            // (`following`).
            for key in written where key != ICloudSync.marksKey {
                file[key] = merged(file: file[key], old: before[key], new: values[key], at: [key], wholly: wholly, renamed: renamed)
            }
            following(&file, written: written, from: before, values: values)
        }
        guard keys.contains("rememberQuestions") else { return }
        QuestionsSwitchOff.configSaved(url, remember: values["rememberQuestions"] != .bool(false))
    }

    /// The lists of objects merged item by item (`merged`), by the field that tells their items apart: a custom command
    /// by its name (as Settings edits one), an extension source by its URL.
    static let itemIdentities = ["customCommands": "name", "extensionSources": "url"]

    /// The new value of a key over what the file holds (`path`: where it is, from the top-level key): objects field by
    /// field, at every depth, with only the fields that changed from `old` to `new` written (one `new` has with another
    /// value takes it, one `old` had and `new` doesn't goes); a field the writer left as it was keeps the file's value,
    /// and so does one neither knows. An object the writer no longer has (an app's profile left setting nothing, which
    /// isn't written) loses only the fields the writer had: what's left of it in the file (fields this version doesn't
    /// know) stays, and it goes only when nothing is; one of `wholly` goes whole, and so does every other spelling of its
    /// key the file has (`isWhole`: one written there since the writer read it too). Inside a key, an object the file no
    /// longer has where the writer's copy had one (a stale copy) is written with only the fields the writer changed. A
    /// list of `itemIdentities` item by item (`mergedItems`, with the list's `renamed`). A synced list (`syncedList`)
    /// takes only what changed from `old` to `new`. Anything else is `new`'s.
    static func merged(file: JSONValue?, old: JSONValue?, new: JSONValue?, at path: [String] = [],
                       wholly: Set<[String]> = [], renamed: [String: [String: String]] = [:]) -> JSONValue? {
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
        case (.object?, nil) where old == nil && wholly.contains(where: { $0.count > path.count && isWhole(Array($0.prefix(path.count)), in: [path]) }):
            // Neither copy writes it (e.g. its last listed member removed) but something in it goes whole: only that goes.
            let left = merged(file: file, old: .object([:]), new: .object([:]), at: path, wholly: wholly)
            return left == .object([:]) ? nil : left
        case (.object?, nil):
            guard case .object? = old, !isWhole(path, in: wholly) else { return nil }
            let left = merged(file: file, old: old, new: .object([:]), at: path, wholly: wholly)
            return left == .object([:]) ? nil : left
        case (nil, .object?) where path.count > 1:
            // The writer's copy had it and the file no longer has it (removed meanwhile): only the fields the writer
            // changed, never its copy's others. (Not a top-level key: there the copy's value may be a default the file
            // never wrote.)
            guard case .object? = old else { return new }
            let changed = merged(file: .object([:]), old: old, new: new, at: path, wholly: wholly)
            return changed == .object([:]) ? nil : changed
        case let (.array(had)?, .array(items)?):
            guard path.count == 1, let identity = itemIdentities[path[0]] else { return new }
            let oldItems: [JSONValue]
            if case let .array(known)? = old { oldItems = known } else { oldItems = [] }
            return .array(mergedItems(file: had, old: oldItems, new: items, by: identity, at: path, wholly: wholly,
                                      renamed: renamed[path[0]] ?? [:]))
        default:
            return new
        }
    }

    /// A synced list (`ICloudSync.listItemKey`; `path` the path of the field: "redaction.customWords") merged as a writer
    /// writes it: only what changed from `old` to `new` (`ICloudSync.listMerged`), so an item another writer (a sync run,
    /// Settings) added or removed meanwhile stays so; a list the file leaves out while it's empty is one
    /// (`ICloudSync.writersList`), and one merged past its limit (two fifth languages) is `new`, the writer's, whole. Only
    /// the custom commands are `new`'s whole when the file holds the same ones in another order (a command this version
    /// can't read put last as the config was written); another list keeps the file's order (a language another writer put
    /// first stays first). A list of `itemIdentities` (the custom commands) is first merged item by item over the file's
    /// (`mergedItems`: the fields this version doesn't know kept, a rename said), and the writer's copy taken as the file
    /// holds each item it has unchanged (`asTheFileHas`), so that only another writer's change of the list counts as one.
    /// Nil (none at all) when it isn't a list merge.
    static func syncedList(file: JSONValue?, old: JSONValue?, new: JSONValue?, at path: [String],
                           wholly: Set<[String]>, renamed: [String: [String: String]]) -> JSONValue?? {
        let key = path.joined(separator: ".")
        guard ICloudSync.listItemKey(key) != nil else { return nil }
        var (old, new) = (old, new)
        if path.count == 1, let identity = itemIdentities[key], case let .array(had)? = file, case let .array(oldItems)? = old,
           case let .array(items)? = new {
            new = .array(mergedItems(file: had, old: oldItems, new: items, by: identity, at: path, wholly: wholly,
                                     renamed: renamed[key] ?? [:]))
            old = .array(asTheFileHas(oldItems, file: had, by: identity))
        }
        return ICloudSync.writersList(file: file, old: old, new: new, key: key, wholeOnReorder: key == ICloudSync.commandsKey, newer: new)
    }

    /// The writer's copy of a list (`items`) with each item the file holds unchanged (the file's item it is, `matched`,
    /// having each of its fields with its value: fields this version doesn't know aside) as the file holds it; the file's
    /// list itself when it holds each of them so and nothing else, in whatever order (a refused entry the config writes
    /// after the working commands, which the file has first): no other writer changed it.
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

    /// Whether `path` is one of `wholly`, ignoring case: an app's id in any spelling (the file may have more than one).
    static func isWhole(_ path: [String], in wholly: Set<[String]>) -> Bool {
        wholly.contains { $0.count == path.count && zip($0, path).allSatisfy { $0.caseInsensitiveCompare($1) == .orderedSame } }
    }

    /// `new`'s items in its order (so one the writer removed or moved is removed or moved), each merged field by field
    /// over the file's item it is: the item of the writer's copy (`old`) it is, by its `identity` (a command's name; the
    /// one it had, for one the writer `renamed`: new identity to former one), and the file's item that one is (`matched`).
    /// The fields the writer didn't change, those this version doesn't know too, stay as the file has them. An item
    /// `old` doesn't have (one added, or a list that came whole from elsewhere: another Mac's, by sync) is written as it
    /// is, never over another item of the file; one only the file has goes, as with the whole list.
    static func mergedItems(file: [JSONValue], old: [JSONValue], new: [JSONValue], by identity: String,
                            at path: [String], wholly: Set<[String]> = [], renamed: [String: String] = [:]) -> [JSONValue] {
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

    /// For each of `items` (`ids`: their identities), the index of the item of `had` (`hadIDs`) it is, among those of its
    /// identity, in three passes, each over every item before the next starts: one equal to it (the same item, as `Config`
    /// writes what it read of it: a refused entry as the file has it, never paired with a working command whose fields it
    /// has), then one that has each of its fields with its value (the same item with fields this version doesn't know),
    /// then the first left (the n-th of a name is the n-th). Each of `had` is matched once; nil: none of its identity is left.
    static func matched(_ items: [JSONValue], _ ids: [JSONValue?], in had: [JSONValue], _ hadIDs: [JSONValue?]) -> [Int?] {
        var left = hadIDs.indices.reduce(into: [JSONValue: [Int]]()) { out, j in if let key = hadIDs[j] { out[key, default: []].append(j) } }
        var pairs = [Int?](repeating: nil, count: items.count)
        for pass in 0..<3 {
            for i in items.indices where pairs[i] == nil {
                guard let key = ids[i], let free = left[key],
                      let j = free.first(where: { pass == 2 || (pass == 0 ? had[$0] == items[i] : has(had[$0], items[i])) }) else { continue }
                pairs[i] = j
                left[key] = free.filter { $0 != j }
            }
        }
        return pairs
    }

    /// Whether `item` has each field of `fields` with its value (an object), or is it (anything else).
    static func has(_ item: JSONValue, _ fields: JSONValue) -> Bool {
        guard case let .object(had) = item, case let .object(wanted) = fields else { return item == fields }
        return wanted.allSatisfy { had[$0.key] == $0.value }
    }
}
