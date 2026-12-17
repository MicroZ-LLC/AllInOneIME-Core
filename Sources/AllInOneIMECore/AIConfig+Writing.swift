import Foundation

// Writing only what changed: a writer's config written into the config file key by key (`writing`), each key merged
// over what the file holds (`merged`), so that what the writer didn't change stays as the file has it.

extension AIConfig {
    /// `config` written into the file at `url` key by key: only `keys` (and their companions) take `config`'s values, a
    /// key `config` no longer writes goes; every other key of the file stays as it was, its text untouched, one this
    /// version doesn't know too. Inside an object-valued key (`appProfiles` per app, `redaction` per field, `openai` …)
    /// only what changed from `old` to `config` is written (`merged`): a field written meanwhile by something else (a
    /// Settings window's save over the Assistant's write, or the other way round) and fields this version doesn't know stay.
    /// `old` is the config the writer last read or wrote. A missing file is written whole (`Config.write`): whether
    /// there is one is decided under `fileLock` with the write, so a file another writer of this process made meanwhile
    /// (an English word learned on a fresh install while Settings saves) is patched, never written over.
    /// `wholly`: the paths (`merged`) of objects the writer removed as a whole (Settings' Remove of an app): they go
    /// with what this version doesn't know of them.
    public static func writing(_ config: Config, from old: Config, keys: Set<String>, at url: URL, wholly: Set<[String]> = []) throws {
        fileLock.lock(); defer { fileLock.unlock() }
        guard FileManager.default.fileExists(atPath: url.path) else { return try config.write(to: url) }
        try writing(encoded(config), from: encoded(old), keys: keys, at: url, wholly: wholly)
    }

    /// `writing` with the config and the one read before as the file holds them (`encoded`), into a file that exists.
    static func writing(_ values: [String: JSONValue], from before: [String: JSONValue], keys: Set<String>, at url: URL,
                        wholly: Set<[String]> = []) throws {
        guard !keys.isEmpty else { return }
        try patchingFile(at: url) { file in
            for key in keys.union(keys.flatMap { companions[$0] ?? [] }) {
                file[key] = merged(file: file[key], old: before[key], new: values[key], at: [key], wholly: wholly)
            }
        }
    }

    /// The lists of objects merged item by item (`merged`), by the field that tells their items apart: a custom command
    /// by its name (as Settings edits one), an extension source by its URL.
    static let itemIdentities = ["customCommands": "name", "extensionSources": "url"]

    /// The new value of a key over what the file holds (`path`: where it is, from the top-level key): objects field by
    /// field, at every depth, with only the fields that changed from `old` to `new` written (one `new` has with another
    /// value takes it, one `old` had and `new` doesn't goes); a field the writer left as it was keeps the file's value,
    /// and so does one neither knows. An object the writer no longer has (an app's profile left setting nothing, which
    /// isn't written) loses only the fields the writer had: what's left of it in the file (fields this version doesn't
    /// know) stays, and it goes only when nothing is; one of `wholly` goes whole. Inside a key, an object the file no
    /// longer has where the writer's copy had one (a stale copy) is written with only the fields the writer changed. A
    /// list of `itemIdentities` item by item (`mergedItems`). Anything else is `new`'s.
    static func merged(file: JSONValue?, old: JSONValue?, new: JSONValue?, at path: [String] = [],
                       wholly: Set<[String]> = []) -> JSONValue? {
        switch (file, new) {
        case let (.object(had)?, .object(newFields)?):
            var fields = had
            let oldFields: [String: JSONValue]
            if case let .object(known)? = old { oldFields = known } else { oldFields = [:] }
            for key in Set(newFields.keys).union(oldFields.keys) where newFields[key] != oldFields[key] {
                fields[key] = merged(file: fields[key], old: oldFields[key], new: newFields[key], at: path + [key], wholly: wholly)
            }
            return .object(fields)
        case (.object?, nil):
            guard case .object? = old, !wholly.contains(path) else { return nil }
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
            return .array(mergedItems(file: had, old: oldItems, new: items, by: identity, at: path, wholly: wholly))
        default:
            return new
        }
    }

    /// `new`'s items in its order (so one the writer removed or moved is removed or moved), each merged field by field
    /// over the file's item it is: the n-th with its `identity` (a command's name) is the file's n-th with it; one renamed
    /// in place (where the writer's copy, `old`, had an item whose identity no item of `new` has) is the file's item of its
    /// former identity. The fields the writer didn't change, those this version doesn't know too, stay as the file has
    /// them. An item the file doesn't have is written as it is; one only the file has goes, as with the whole list.
    static func mergedItems(file: [JSONValue], old: [JSONValue], new: [JSONValue], by identity: String,
                            at path: [String], wholly: Set<[String]> = []) -> [JSONValue] {
        func id(_ item: JSONValue) -> JSONValue? {
            guard case let .object(fields) = item else { return nil }
            return fields[identity]
        }
        func places(_ items: [JSONValue]) -> [JSONValue: [Int]] {
            items.indices.reduce(into: [:]) { out, i in if let key = id(items[i]) { out[key, default: []].append(i) } }
        }
        let inFile = places(file), inOld = places(old), newIDs = new.map(id), kept = Set(newIDs.compactMap { $0 })
        return new.indices.map { i in
            guard var key = newIDs[i] else { return new[i] }
            var n = newIDs[..<i].filter { $0 == key }.count
            var mine = inOld[key].flatMap { $0.indices.contains(n) ? old[$0[n]] : nil }
            if mine == nil, old.indices.contains(i), let was = id(old[i]), !kept.contains(was) {
                // Renamed where it was: the item it was before.
                (key, n, mine) = (was, (inOld[was] ?? []).firstIndex(of: i) ?? 0, old[i])
            }
            guard let place = inFile[key], place.indices.contains(n) else { return new[i] }
            return merged(file: file[place[n]], old: mine, new: new[i], at: path + ["[\(i)]"], wholly: wholly) ?? new[i]
        }
    }
}
