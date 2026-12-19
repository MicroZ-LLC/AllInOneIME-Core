import Foundation

extension ClaudeSession {
    /// The user's Claude Code settings file: settings.json in `CLAUDE_CONFIG_DIR` when the environment the session runs
    /// with sets it, else in ~/.claude.
    public static func userSettingsFile(environment: [String: String] = ProcessInfo.processInfo.environment,
                                        home: URL = CorePaths.home) -> URL {
        let configured = environment["CLAUDE_CONFIG_DIR"].map { ($0 as NSString).expandingTildeInPath } ?? ""
        let directory = configured.isEmpty ? home.appendingPathComponent(".claude", isDirectory: true)
            : URL(fileURLWithPath: configured, isDirectory: true)
        return directory.appendingPathComponent("settings.json")
    }

    /// `settings` (a settings.json's content) with only `providerSettingKeys`, as JSON; nil when it is a JSON object
    /// read whole that holds none of them (an empty `env` counts as none), or that has no content at all (empty, or only
    /// spaces, tabs and newlines, as a file just created or cleared is: it can set no gateway). Throws
    /// `ClaudeSessionError.settingsUnreadable` when it isn't one read whole (not JSON, not an object, nested past
    /// `OutsideJSON.maximumDepth`): what it says of how Claude Code reaches a model (a gateway) isn't known then, not even
    /// that it says nothing.
    static func keptProviderSettings(_ settings: Data) throws -> Data? {
        if settings.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) { return nil }
        guard let object = try? OutsideJSON.object(with: settings) as? [String: Any] else {
            throw ClaudeSessionError.settingsUnreadable
        }
        var kept: [String: Any] = [:]
        for key in providerSettingKeys {
            guard let value = object[key], !(value is NSNull) else { continue }
            if let env = value as? [String: Any], env.isEmpty { continue }
            kept[key] = value
        }
        guard !kept.isEmpty else { return nil }
        return try JSONSerialization.data(withJSONObject: kept, options: [.sortedKeys, .prettyPrinted])
    }
}

extension ClaudeSessionStore {
    /// One write of the provider settings at a time in the process (`copyProviderSettings`).
    private static let writing = NSLock()

    /// The provider settings in `user` (the user's settings.json) written for `--settings`, readable by the user only
    /// (an `env` may hold a key), in a folder of theirs alone; nil, and no file, when there are none: no file at `user` (only "no such file" is none),
    /// or one read whole with none of them (or with no content). Throws when it may have some that can't be passed on, since a start without
    /// them would go around the gateway the user set (`env.ANTHROPIC_BASE_URL`): `ClaudeSessionError.settingsUnreadable`
    /// when `user` is there but can't be read (no permission, a folder, an I/O error) or read whole
    /// (`ClaudeSession.keptProviderSettings`), the copy of an earlier start left as it is; and when they were read but
    /// can't be written (the session's folder or the copy's path not writable, its permissions not set to the user's
    /// only): the write's own error would let the provider answer (`FastRoute.fallbackNote`), around the gateway too.
    /// Read again for each start, never remembered: once the file is fixed, the next start has them.
    /// One at a time, from the read of `user` to the write: two starts at once (a prewarm's and a question's) each wrote
    /// it, and one that read `user` before the user changed it and wrote last left the settings from before the change
    /// for every start after. A link in the file's place is replaced, never written through
    /// (`SystemFileOps.writeCredential`): the key never lands in a file the link points to.
    func copyProviderSettings(from user: URL) throws -> URL? {
        try Self.writing.withLock {
            let settings: Data?
            switch StoreFile.read(user) {
            case .missing: settings = nil
            case .unreadable, .undecodable: throw ClaudeSessionError.settingsUnreadable
            case let .value(data): settings = try ClaudeSession.keptProviderSettings(data)
            }
            guard let settings else {
                try? FileManager.default.removeItem(at: providerSettingsFile)
                return nil
            }
            do {
                try SystemFileOps.writeCredential(settings, to: providerSettingsFile)
            } catch {
                throw ClaudeSessionError.settingsUnreadable
            }
            return providerSettingsFile
        }
    }

    /// `copyProviderSettings`, nil when it throws: for a caller that only looks for the file (the tests). Not public:
    /// nil drops why, and a start that took it as "none" would go around the gateway; a start throws with
    /// `copyProviderSettings` (`ClaudeSessionManager.providerSettings`).
    func writeProviderSettings(from user: URL) -> URL? {
        try? copyProviderSettings(from: user)
    }
}
