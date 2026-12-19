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
    /// awaiting confirmation go in as one: the marks worked out from the commands the file will hold and the approvals it
    /// holds (`marked`), as a change from the file's marks (`marks`), not from those the run read: a mark the run read and
    /// Settings took away meanwhile (a Delete of a command the merge brings back) is written again. Which of the run's
    /// sync keys the file holds as written is for the run to read back (`ICloudSyncEngine`), and when Settings saved
    /// what it finds (`saveMet(at:)`). The top-level keys written, some maybe only in part. A run's write is bound to the
    /// file the run read (`runRead`): a profile switched since refuses it (it throws), the file switched to as it was; so
    /// does that file gone (none is written whole then).
    @discardableResult
    public static func writeConfig(_ config: Config, readAs old: Config, keys: Set<String>, at url: URL) throws -> Set<String> {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }  // from the file's read to its write
        let source = runRead(of: url)  // ICloudSync+RunRead.swift
        guard source != nil || FileManager.default.fileExists(atPath: url.path) else {
            try config.write(to: url)
            return keys
        }
        let current = (try? Config.load(from: url)) ?? old
        let now = AIConfig.encoded(current), then = AIConfig.encoded(old)
        // Saved since the run read it: when, as the file's date says before this write dates it.
        savesMet.withLock { $0[url.path] = now == then ? nil : ICloudSyncEngine.modificationDate(url) }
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
                file[commandsKey] = AIConfig.merged(file: now[commandsKey], old: then[commandsKey], new: values[commandsKey], at: [commandsKey])
            }
            if let ending = marked(file, approved: current) { values[marksKey] = AIConfig.encoded(ending)[marksKey] }
            if values[marksKey] == now[marksKey] { write.remove(marksKey) } else { write.insert(marksKey) }
        }
        guard !write.isEmpty else { return [] }
        // The run's marks are the whole set, not a change of those it read: written as a change of the file's (`following`).
        var from = then
        from[marksKey] = now[marksKey]
        try AIConfig.writing(values, from: from, keys: write, at: url, readFrom: source)
        return write
    }

    /// `new` (a run's value of a key, read as `old`) with `old`'s value wherever `file` (the key in the file now) changed
    /// it since: fields of objects one by one, at every depth; anything else whole. Written from `old`, it leaves exactly
    /// the file's changes. A synced list is the file's with the run's difference applied, the file's version of an item
    /// both changed kept (`writersList`, `fileWins`): written from `old` (`AIConfig.merged`), it stays so; merged past
    /// its limit (two fifth languages), it is `old`, which leaves the file's list, Settings' newer change, whole.
    static func keepingChanges(new: AIConfig.JSONValue?, old: AIConfig.JSONValue?, file: AIConfig.JSONValue?, key: String) -> AIConfig.JSONValue? {
        if new == old || file == old { return new }
        if let list = writersList(file: file, old: old, new: new, key: key, fileWins: { _ in true }, newer: old) { return list }
        guard case let .object(newFields)? = new, case let .object(oldFields)? = old, case let .object(fileFields)? = file else {
            return old
        }
        var out: [String: AIConfig.JSONValue] = [:]
        for name in Set(newFields.keys).union(oldFields.keys) {
            out[name] = keepingChanges(new: newFields[name], old: oldFields[name], file: fileFields[name], key: key + "." + name)
        }
        return .object(out)
    }

    /// When another writer (Settings) saved the config file, by its path, as `writeConfig` found it under the lock (the
    /// file changed since the run read it): the time of what the save changed, kept apart from the run's own write, which
    /// dates the file later. Until the run takes it (`saveMet(at:)`).
    private static let savesMet = Locked(initialState: [String: Date]())

    /// The time of the save `writeConfig` last found in the config file at `url` (`savesMet`), taken; nil when it found
    /// none.
    static func saveMet(at url: URL) -> Date? {
        savesMet.withLock { $0.removeValue(forKey: url.path) }
    }

    /// The key of this Mac's marks of the custom commands from other Macs awaiting confirmation here
    /// (`Config.unconfirmedCommands`, decision 26): this Mac's own, never synced.
    static let marksKey = "unconfirmedCommands"

    /// The marks (`marksKey`) a writer's save leaves in the config file, `file` (the save's other keys written into it,
    /// its custom commands merged), the save changing them from `old` to `new` with its custom commands `saved`: the
    /// file's, with that change applied, never the save's whole over a mark another writer put in meanwhile (a run's
    /// of a command it brought, `writeConfig`, between Settings' read and its save). A mark the save took away goes
    /// where the save holds the command it marks (with that program: an Allow, an edit, which confirm it); taken away
    /// with its command (a Delete), it stays as long as the file holds that command (one another Mac edited, which the
    /// merge kept). A mark of no command the file holds goes. Left out when none is left, as the config file does.
    static func marks(_ file: [String: AIConfig.JSONValue], old: AIConfig.JSONValue?, new: AIConfig.JSONValue?,
                      saved: AIConfig.JSONValue?) -> AIConfig.JSONValue? {
        func read(_ value: AIConfig.JSONValue?) -> [CustomCommand.Unconfirmed] {
            value.flatMap { decodes([CustomCommand.Unconfirmed].self, $0) } ?? []
        }
        func commands(_ value: AIConfig.JSONValue?) -> [CustomCommand] {
            value.flatMap { decodes([CustomCommand.Entry].self, $0) }?.compactMap(\.command) ?? []
        }
        let (before, after, saving) = (read(old), read(new), commands(saved))
        var ending = read(file[marksKey]).filter { mark in
            after.contains(mark) || !before.contains(mark) || !saving.contains(where: mark.marks)
        }
        ending += after.filter { !before.contains($0) && !ending.contains($0) }
        let held = commands(file[commandsKey])
        var config = Config.default
        config.unconfirmedCommands = ending.filter { mark in held.contains(where: mark.marks) }
        return AIConfig.encoded(config)[marksKey]
    }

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

extension AIConfig {
    /// What follows from the keys `written` into `file` by a writer (`writing`; `before` and `values` its config before
    /// and after its change, as the file holds them): the one in use leads its list (a list merged with the file's may
    /// start with another than the writer's); and the marks of the custom commands awaiting confirmation, written, are
    /// the writer's change of them (`ICloudSync.marks`), never its marks whole.
    static func following(_ file: inout [String: JSONValue], written: Set<String>, from before: [String: JSONValue],
                          values: [String: JSONValue]) {
        if written.contains("outputLanguages"), case let .array(codes)? = file["outputLanguages"], let first = codes.first {
            file["outputLanguage"] = first
        }
        if written.contains("inputLanguages"), let first = file["inputLanguages"]?.strings?.first(where: { Language(rawValue: $0) != nil }) {
            file["defaultInput"] = .string(first)
        }
        let marks = ICloudSync.marksKey
        if written.contains(marks) {
            file[marks] = ICloudSync.marks(file, old: before[marks], new: values[marks], saved: values[ICloudSync.commandsKey])
        }
    }
}
