import Foundation

extension Config {
    /// Loads the config file. A missing file yields `Config.default`; a malformed file throws.
    public static func load(from url: URL = defaultURL) throws -> Config {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return .fresh
        }
        return try decoded(data, from: url)
    }

    /// The config in `data`, the bytes of the file at `url` (`load`); `ConfigError.malformed` when they aren't one.
    static func decoded(_ data: Data, from url: URL) throws -> Config {
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            throw ConfigError.malformed(path: url.path, detail: String(describing: error))
        }
    }

    /// A config read for a save of a change to it (`loadFollowingLinks`): the config, and the file it was read from (nil:
    /// not read so).
    typealias Read = (config: Config, file: SystemFileOps.LinkTarget?)

    /// `load` for a save of what it reads (`change`; Settings, `SettingsStore`; a sync run, `ICloudSyncEngine.run`): a
    /// link at `url` (the user's dotfiles) followed as a save follows it (`SystemFileOps.readFollowingLinks`), and the
    /// file the config was read from, which that save is bound to (`AIConfig.writing`'s `readFrom`). When there is none
    /// (the config a new user's, `fresh`, as `load` says), where none was (its `found` false): the path, links followed,
    /// and its folder as found; that save makes the file there or is refused, never goes into a file a link leads to by
    /// then (another profile switched to).
    static func loadFollowingLinks(_ url: URL) throws -> Read {
        var file = SystemFileOps.LinkTarget(try SystemFileOps.linkedFile(url) ?? url)
        let data: Data
        do {
            data = try file.read()
        } catch CocoaError.fileReadNoSuchFile {
            return (.fresh, file)
        }
        return (try decoded(data, from: url), file)
    }
}
