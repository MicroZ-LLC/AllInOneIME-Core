import Foundation

extension ICloudSync {
    public static func knownFields(of key: String) -> Set<String>? {
        if key.hasPrefix(appPrefix) {
            return [
                "inputLanguage", "rewriteStyles", "typeOut", "noAI", "translateAlways", "autocomplete", "suggestions",
                "suggestionsInsert",
            ]
        }
        switch key {
        case "redaction": return ["enabled", "emails", "phones", "cards", "keys", "ips", "customWords"]
        case "anthropic", "gemini", "openai": return ["model", "baseURL", "effort", "temperature"]
        case presetsKey: return Set(PresetCommand.allCases.map(\.rawValue))
        default: return nil
        }
    }

    static let presetsKey = "presetCommands"

    public static let thisMacsOwnAppFields: Set<String> = ["autocomplete", "suggestions"]

    static func syncedPart(of profile: AIConfig.JSONValue) -> AIConfig.JSONValue? {
        guard case var .object(fields) = profile else { return profile }
        for field in thisMacsOwnAppFields { fields[field] = nil }
        return fields.isEmpty ? nil : .object(fields)
    }

    static func withThisMacsOwn(_ incoming: AIConfig.JSONValue?, own: AIConfig.JSONValue?) -> AIConfig.JSONValue? {
        var fields: [String: AIConfig.JSONValue] = [:]
        if case let .object(theirs)? = incoming { fields = theirs } else if let incoming { return incoming }
        for field in thisMacsOwnAppFields {
            fields[field] = nil
            if case let .object(mine)? = own, let value = mine[field] { fields[field] = value }
        }
        return fields.isEmpty ? nil : .object(fields)
    }

    public static func carryingUnknownFields(of theirs: AIConfig.JSONValue?, into mine: AIConfig.JSONValue?, key: String) -> AIConfig
        .JSONValue?
    {
        guard let known = knownFields(of: key) else { return nil }
        let mine = key == presetsKey ? mine ?? .object([:]) : mine
        let carried = carrying(of: theirs, into: mine, known: known)
        guard key == presetsKey, case let .object(icloud)? = theirs, case var .object(presets)? = carried ?? mine else { return carried }
        var changed = carried != nil
        for preset in known {
            guard let entry = carrying(of: icloud[preset], into: presets[preset], known: PresetOverride.fields) else { continue }
            presets[preset] = entry
            changed = true
        }
        return changed ? .object(presets) : nil
    }

    private static func carrying(of theirs: AIConfig.JSONValue?, into mine: AIConfig.JSONValue?, known: Set<String>) -> AIConfig.JSONValue?
    {
        guard case let .object(icloud)? = theirs, case var .object(fields)? = mine else { return nil }
        let unknown = icloud.filter { !known.contains($0.key) && fields[$0.key] == nil }
        guard !unknown.isEmpty else { return nil }
        for (name, value) in unknown { fields[name] = value }
        return .object(fields)
    }

    public static func collapsingAppKeys(_ remote: [String: Entry]) -> [String: Entry] {
        var newest: [String: String] = [:]
        for key in remote.keys.sorted() where key.hasPrefix(appPrefix) {
            let id = key.lowercased()
            if let other = newest[id], let a = remote[other], let b = remote[key], a.stamp >= b.stamp { continue }
            newest[id] = key
        }
        return remote.filter { !$0.key.hasPrefix(appPrefix) || newest[$0.key.lowercased()] == $0.key }
    }

    public static func matchingAppKeys(_ local: [String: AIConfig.JSONValue], to known: some Sequence<String>) -> [String: AIConfig
        .JSONValue]
    {
        var spelled: [String: String] = [:]
        for key in known.sorted() where key.hasPrefix(appPrefix) { spelled[key.lowercased()] = spelled[key.lowercased()] ?? key }
        var out: [String: AIConfig.JSONValue] = [:]
        for (key, value) in local {
            guard key.hasPrefix(appPrefix), let other = spelled[key.lowercased()], other != key, local[other] == nil else {
                out[key] = value
                continue
            }
            out[other] = value
        }
        return out
    }

    static func appProblem(_ key: String, _ value: AIConfig.JSONValue) -> Problem? {
        guard AppProfile.isBundleID(String(key.dropFirst(appPrefix.count))), case let .object(fields) = value,
            decodes(AppProfile.self, value) != nil
        else { return .wrongType }
        if let language = fields["inputLanguage"], language != .null {
            guard case let .string(code) = language else { return .wrongType }
            if Input(rawValue: code) == nil { return .unknownValue }
        }
        if let styles = fields["rewriteStyles"], styles != .null, styles.strings == nil { return .wrongType }
        for flag in ["typeOut", "noAI", "translateAlways", "autocomplete"] {
            guard let field = fields[flag], field != .null else { continue }
            guard case .bool = field else { return .wrongType }
        }
        if let insert = fields["suggestionsInsert"], insert != .null { return insertProblem(insert) }
        return nil
    }
}
