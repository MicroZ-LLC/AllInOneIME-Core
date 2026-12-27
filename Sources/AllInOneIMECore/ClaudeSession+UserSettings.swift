import Foundation

extension ClaudeSession {
    public static func userSettingsFile(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = CorePaths.home
    ) -> URL {
        let configured = environment["CLAUDE_CONFIG_DIR"].map { ($0 as NSString).expandingTildeInPath } ?? ""
        let directory =
            configured.isEmpty
            ? home.appendingPathComponent(".claude", isDirectory: true)
            : URL(fileURLWithPath: configured, isDirectory: true)
        return directory.appendingPathComponent("settings.json")
    }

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
    private static let writing = NSLock()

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

    func writeProviderSettings(from user: URL) -> URL? {
        try? copyProviderSettings(from: user)
    }
}
