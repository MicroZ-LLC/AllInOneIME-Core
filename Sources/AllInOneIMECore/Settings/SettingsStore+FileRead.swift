import Foundation

extension SettingsStore {
    /// The config file read away from the store's thread, for a store whose thread may not wait for a file (the Mac's
    /// window: the main thread, which typing in every app waits for). Made on any thread, given to the store on its own
    /// (`reloadIfChanged(_:)`).
    public struct FileRead: Sendable {
        let date: Date?
        /// The store's `fileDate` the read started from: taken only while the store's is still that one.
        let since: Date?
        let exists: Bool
        /// The config, and the file it was read from (what a save is bound to: `SettingsStore.readFrom`).
        let config: Result<Config.Read, Error>

        /// The file at `url` read now, on the caller's thread; nil: its date is still `date` (the store's `fileDate`),
        /// so nothing changed it and nothing is read.
        public init?(_ url: URL, since date: Date?) {
            let now = SettingsStore.modificationDate(url)
            guard now != date else { return nil }
            self.date = now
            since = date
            exists = FileManager.default.fileExists(atPath: url.path)
            config = Result { try Config.loadFollowingLinks(url) }
        }
    }

    /// `reloadIfChanged()` with the file read elsewhere (`FileRead`): shown only while the store's `fileDate` is still
    /// the one the read started from. The store read or wrote the file meanwhile (a save, another read arrived first,
    /// newer or not), the read is dropped: an older file never replaces what the store has since. Whether anything was
    /// taken.
    @discardableResult
    public func reloadIfChanged(_ read: FileRead) -> Bool {
        guard persists, read.since == fileDate, read.date != fileDate else { return false }
        // No file: a new user's settings where the store has them (`fresh`), as `reloadIfChanged()` reads one, bound to
        // where the read found none.
        took(read.exists ? read.config : fresh.map { newUser in read.config.map { (newUser(), $0.file) } } ?? read.config, dated: read.date)
        return true
    }

    /// The settings in the file at `url`, and the file they were read from (`Config.loadFollowingLinks`, a link followed
    /// as a save follows it): `fresh`'s when there is none (else `Config.fresh`), read from no file: bound to where none
    /// is, as `loadFollowingLinks` binds it (the path, links followed, and its folder).
    static func read(_ url: URL, fresh: (() -> Config)?) throws -> Config.Read {
        if let fresh, !FileManager.default.fileExists(atPath: url.path) {
            return (fresh(), SystemFileOps.LinkTarget(try SystemFileOps.linkedFile(url) ?? url))
        }
        return try Config.loadFollowingLinks(url)
    }

    /// A save failed (`save`): `config` back to the file as it was read or last written here. "Remember recent questions"
    /// back on over a switch to off that wasn't saved ends that switch-off once its clear has run
    /// (`QuestionsSwitchOff.saveFailed`): the questions sync again, as Settings shows.
    func rollBack() {
        guard let written else { return }
        if written.rememberQuestions, !config.rememberQuestions { QuestionsSwitchOff.saveFailed(configURL) }
        config = written
    }

    /// Snapshot the unsaved fields on the window's thread. The returned work uses only values, so closing the
    /// window needn't wait for disk access or notify any of the window's observers from a worker.
    public func saveOnQuit(words: (field: String, shown: [String])? = nil) -> @Sendable () -> Void {
        guard persists, canSave, let written else { return {} }
        return { [config, configURL, readFrom] in
            do {
                if config != written {  // bound to the file read, as `save` is
                    try AIConfig.writing(config, from: written, keys: AIConfig.changedKeys(written, config), at: configURL, readFrom: readFrom)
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
