import Foundation

/// The config file written by a run (`ICloudSyncEngine.run`), with what Settings saved meanwhile.
extension ICloudSync {
    /// Writes `keys` of `config` into the config file at `url` (`AIConfig.writing`), leaving what changed in the file
    /// since the run read it as `old` (Settings saved meanwhile): that change stays, and goes up as a local change next
    /// run. Field by field, at every depth: inside an object-valued key (`appProfiles` per app and per field, `redaction`
    /// per switch and its words, a provider's settings) only the fields Settings changed are left, and the run's other
    /// fields are written, so a save of one app's settings (or one switch) never keeps the run from writing another's.
    /// A synced list goes in as the run's difference, on top of Settings' list, Settings' version of an item both changed
    /// kept (`keepingChanges`: the edit saved during the run is the newer); another list or a plain value Settings
    /// changed is left whole (and the one in use with the languages). The custom commands and this Mac's marks of those
    /// awaiting confirmation go in as one (`marks`). Which of the run's sync keys the file holds as written is for the
    /// run to read back (`ICloudSyncEngine`). The top-level keys written, some maybe only in part.
    @discardableResult
    public static func writeConfig(_ config: Config, readAs old: Config, keys: Set<String>, at url: URL) throws -> Set<String> {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }  // from the file's read to its write
        guard FileManager.default.fileExists(atPath: url.path) else {
            try config.write(to: url)
            return keys
        }
        let current = (try? Config.load(from: url)) ?? old
        let now = AIConfig.encoded(current), then = AIConfig.encoded(old)
        var values = AIConfig.encoded(config)
        var write = Set<String>()
        for key in keys {
            let companions = AIConfig.companions[key] ?? []
            if ([key] + companions).allSatisfy({ now[$0] == then[$0] }) {
                write.insert(key)
                continue
            }
            // Written with its companion, which Settings changed: both stay as Settings saved them; a list is merged (the
            // one in use then leads it: `AIConfig.writing`).
            guard companions.isEmpty || listItemKey(key) != nil else { continue }
            let value = keepingChanges(new: values[key], old: then[key], file: now[key], key: key)
            values[key] = value
            if value != then[key] { write.insert(key) }
        }
        if keys.contains(commandsKey) || keys.contains(marksKey) {
            // The commands as the file will hold them (`AIConfig.writing`), and their marks from them.
            var file = now
            if write.contains(commandsKey) {
                file[commandsKey] = AIConfig.merged(file: now[commandsKey], old: then[commandsKey], new: values[commandsKey], key: commandsKey)
            }
            if let ending = marked(file, approved: current) { values[marksKey] = AIConfig.encoded(ending)[marksKey] }
            if values[marksKey] == now[marksKey] { write.remove(marksKey) } else { write.insert(marksKey) }
        }
        guard !write.isEmpty else { return [] }
        try AIConfig.writing(values, from: then, keys: write, at: url)
        return write
    }

    /// `new` (a run's value of a key, read as `old`) with `old`'s value wherever `file` (the key in the file now) changed
    /// it since: fields of objects one by one, at every depth; anything else whole. Written from `old`, it leaves exactly
    /// the file's changes. A synced list is the file's with the run's difference applied, the file's version of an item
    /// both changed kept (`listMerged`, `fileWins`): written from `old` (`AIConfig.merged`), it stays so.
    static func keepingChanges(new: AIConfig.JSONValue?, old: AIConfig.JSONValue?, file: AIConfig.JSONValue?, key: String) -> AIConfig.JSONValue? {
        if new == old || file == old { return new }
        if let list = listMerged(file: file, old: old, new: new, key: key, fileWins: { _ in true }) { return list }
        guard case let .object(newFields)? = new, case let .object(oldFields)? = old, case let .object(fileFields)? = file else {
            return old
        }
        var out: [String: AIConfig.JSONValue] = [:]
        for name in Set(newFields.keys).union(oldFields.keys) {
            out[name] = keepingChanges(new: newFields[name], old: oldFields[name], file: fileFields[name], key: key + "." + name)
        }
        return .object(out)
    }

    /// The key of this Mac's marks of the custom commands from other Macs awaiting confirmation here
    /// (`Config.unconfirmedCommands`, decision 26): this Mac's own, never synced.
    static let marksKey = "unconfirmedCommands"

    /// `file` (the config file as a run writes it) read as a config, its custom commands marked (`marksKey`) from those
    /// commands and the approvals of `approved` (the file as it is when the run writes): each `suggestions` command is
    /// marked unless its program is one `approved` runs, made, saved or allowed on this Mac (`Config.unconfirmed(after:)`:
    /// a confirmation is of the program). Whatever Settings saved during the run (an edit, an Allow or a Delete of one
    /// awaiting confirmation takes its mark away), a command the run brought with a program this Mac never approved stays
    /// marked: Settings' marks are never kept whole over the run's commands. Nil when `file` can't be read as a config.
    static func marked(_ file: [String: AIConfig.JSONValue], approved: Config) -> Config? {
        guard var ending = decodes(Config.self, .object(file)) else { return nil }
        ending.unconfirmedCommands = ending.unconfirmed(after: approved)
        return ending
    }
}
