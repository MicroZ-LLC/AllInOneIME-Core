import Foundation

extension Config {
    @discardableResult
    public static func writeRewriteStyleMigration(at url: URL = defaultURL, language: String = UIText.language) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        var wrote = false, perApp = 0
        try AIConfig.patchingFile(at: url) { file in
            if case let .object(apps)? = file["appProfiles"] {
                perApp =
                    apps.values.filter { if case let .object(fields) = $0 { return fields["rewriteStyles"] != nil } else { return false } }
                    .count
            }
            guard let styles = file["rewriteStyles"] else { return }
            var legacy = Config.default
            legacy.rewriteStyles = styles.strings ?? RewriteStyle.defaultNames
            var presets: [String: AIConfig.JSONValue] = [:]
            if case let .object(fields)? = file["presetCommands"] { presets = fields }
            var improve: [String: AIConfig.JSONValue] = [:]
            if case let .object(fields)? = presets[PresetCommand.improve.rawValue] { improve = fields }
            let ownPrompt: Bool
            if case let .string(text)? = improve["prompt"] {
                ownPrompt = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            } else {
                ownPrompt = false
            }
            if !ownPrompt, let prompt = legacy.migratedImprovePrompt(language: language) {
                improve["prompt"] = .string(prompt)
                presets[PresetCommand.improve.rawValue] = .object(improve)
                file["presetCommands"] = .object(presets)
            }
            file.removeValue(forKey: "rewriteStyles")
            wrote = true
        }
        if perApp > 0 { log.notice("per-app rewrite styles left in the file and ignored: \(perApp)") }
        return wrote
    }

    func encodePresets(into c: inout KeyedEncodingContainer<CodingKeys>) throws {
        let kept = presetCommands.filter { !$0.value.isEmpty }
        if !kept.isEmpty { try c.encode(kept, forKey: .presetCommands) }
        try c.encodeIfPresent(addonCommands, forKey: .addonCommands)
        if rewriteStyles != RewriteStyle.defaultNames { try c.encode(rewriteStyles, forKey: .rewriteStyles) }
    }

    static func isPresetCommands(_ value: AIConfig.JSONValue) -> Bool {
        guard case let .object(presets) = value else { return false }
        return presets.values.allSatisfy { if case .object = $0 { return true } else { return false } }
    }

    static func decodeAddons(_ c: KeyedDecodingContainer<CodingKeys>) -> [String]? {
        (try? c.decodeIfPresent([String].self, forKey: .addonCommands)).flatMap { $0 }
    }

    static func decodePresets(_ c: KeyedDecodingContainer<CodingKeys>) -> [String: PresetOverride] {
        (try? c.decodeIfPresent([String: AIConfig.JSONValue].self, forKey: .presetCommands))?.compactMapValues { value in
            guard case .object = value, let data = try? JSONEncoder().encode(value) else { return nil }
            return try? JSONDecoder().decode(PresetOverride.self, from: data)
        } ?? [:]
    }
}
