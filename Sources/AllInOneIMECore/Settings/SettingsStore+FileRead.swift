import Foundation

extension SettingsStore {
    public struct FileRead: Sendable {
        let date: Date?
        let since: Date?
        let exists: Bool
        let config: Result<Config.Read, Error>

        public init?(_ url: URL, since date: Date?) {
            let now = SettingsStore.modificationDate(url)
            guard now != date else { return nil }
            self.date = now
            since = date
            exists = FileManager.default.fileExists(atPath: url.path)
            config = Result { try Config.loadFollowingLinks(url) }
        }
    }

    @discardableResult
    public func reloadIfChanged(_ read: FileRead) -> Bool {
        guard persists, read.since == fileDate, read.date != fileDate else { return false }
        took(read.exists ? read.config : fresh.map { newUser in read.config.map { (newUser(), $0.file) } } ?? read.config, dated: read.date)
        return true
    }

    static func read(_ url: URL, fresh: (() -> Config)?) throws -> Config.Read {
        if let fresh, !FileManager.default.fileExists(atPath: url.path) {
            return (fresh(), SystemFileOps.LinkTarget(try SystemFileOps.linkedFile(url) ?? url))
        }
        return try Config.loadFollowingLinks(url)
    }

    func saved(_ change: (inout Config) -> Void) -> String? {
        let failures = failedSaves
        var changed = config
        change(&changed)
        config = changed
        save()
        return failedSaves == failures ? nil : saveError ?? ""
    }

    func rollBack() {
        guard let written else { return }
        if written.rememberQuestions, !config.rememberQuestions { QuestionsSwitchOff.saveFailed(configURL) }
        config = written
    }

    public func saveOnQuit(words: (field: String, shown: [String])? = nil) -> @Sendable () -> Void {
        guard persists, canSave, let written else { return {} }
        return { [config, configURL, readFrom] in
            do {
                if config != written {
                    try AIConfig.writing(
                        config, from: written, keys: AIConfig.changedKeys(written, config), at: configURL, readFrom: readFrom)
                }
                if let words {
                    let current = SettingsStore(configURL: configURL)
                    current.saveWords(field: words.field, shown: words.shown)
                    if current.saveError != nil || !current.canSave { Self.log.error("Couldn't save hidden words on quit") }
                }
            } catch {
                Self.log.error("Couldn't save settings on quit")
            }
        }
    }
}
