import Foundation

extension ICloudSync {
    @discardableResult
    public static func writeConfig(_ config: Config, readAs old: Config, keys: Set<String>, at url: URL) throws -> Set<String> {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        let source = runRead(of: url)
        guard source != nil || FileManager.default.fileExists(atPath: url.path) else {
            try config.write(to: url)
            return keys
        }
        let current = (try? Config.load(from: url)) ?? old
        let now = AIConfig.encoded(current), then = AIConfig.encoded(old)
        savesMet.withLock { $0[url.path] = now == then ? nil : ICloudSyncEngine.modificationDate(url) }
        var values = AIConfig.encoded(config)
        var write = Set<String>()
        for key in keys {
            let companions = AIConfig.companions[key] ?? []
            if ([key] + companions).allSatisfy({ now[$0] == then[$0] }) {
                write.insert(key)
                continue
            }
            guard companions.isEmpty || listItemKey(key) != nil else { continue }
            let value = keepingChanges(new: values[key], old: then[key], file: now[key], key: key)
            values[key] = value
            if value != then[key] { write.insert(key) }
        }
        if keys.contains(commandsKey) || keys.contains(marksKey) {
            var file = now
            if write.contains(commandsKey) {
                file[commandsKey] = AIConfig.merged(
                    file: now[commandsKey], old: then[commandsKey], new: values[commandsKey], at: [commandsKey])
            }
            if let ending = marked(file, approved: current) { values[marksKey] = AIConfig.encoded(ending)[marksKey] }
            if values[marksKey] == now[marksKey] { write.remove(marksKey) } else { write.insert(marksKey) }
        }
        guard !write.isEmpty else { return [] }
        var from = then
        from[marksKey] = now[marksKey]
        try AIConfig.writing(values, from: from, keys: write, at: url, readFrom: source)
        return write
    }

    static func keepingChanges(new: AIConfig.JSONValue?, old: AIConfig.JSONValue?, file: AIConfig.JSONValue?, key: String) -> AIConfig
        .JSONValue?
    {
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

    private static let savesMet = Locked(initialState: [String: Date]())

    static func saveMet(at url: URL) -> Date? {
        savesMet.withLock { $0.removeValue(forKey: url.path) }
    }

    static let marksKey = "unconfirmedCommands"

    static func marks(
        _ file: [String: AIConfig.JSONValue], old: AIConfig.JSONValue?, new: AIConfig.JSONValue?,
        saved: AIConfig.JSONValue?
    ) -> AIConfig.JSONValue? {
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

    static func marked(_ file: [String: AIConfig.JSONValue], approved: Config) -> Config? {
        guard var ending = decodes(Config.self, .object(file)) else { return nil }
        ending.unconfirmedCommands = ending.unconfirmed(after: approved)
        return ending
    }
}

extension AIConfig {
    static func following(
        _ file: inout [String: JSONValue], written: Set<String>, from before: [String: JSONValue],
        values: [String: JSONValue]
    ) {
        if written.contains("outputLanguages"), case let .array(codes)? = file["outputLanguages"], let first = codes.first {
            file["outputLanguage"] = first
        }
        if written.contains("inputLanguages"), let first = file["inputLanguages"]?.strings?.first(where: { Language(rawValue: $0) != nil })
        {
            file["defaultInput"] = .string(first)
        }
        let marks = ICloudSync.marksKey
        if written.contains(marks) {
            file[marks] = ICloudSync.marks(file, old: before[marks], new: values[marks], saved: values[ICloudSync.commandsKey])
        }
    }
}
