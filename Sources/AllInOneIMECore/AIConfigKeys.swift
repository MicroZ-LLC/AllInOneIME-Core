import Foundation

extension AIConfig {
    public static func droppingKeys(_ sentence: String) -> (text: String, dropped: Bool, provider: Provider?) {
        let found = Redaction.find(sentence, settings: keysOnly).filter { $0.kind == .key }
        guard !found.isEmpty else { return (sentence, false, nil) }
        let ns = sentence as NSString
        let keys = found.map { ns.substring(with: $0.range) }
        let out = NSMutableString(string: sentence)
        for item in found.reversed() { out.replaceCharacters(in: item.range, with: "") }
        let text = (out as String).split(whereSeparator: { $0 == " " }).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let provider: Provider? = keys.lazy.compactMap { key -> Provider? in
            if key.hasPrefix("sk-ant-") { return .anthropic }
            if key.hasPrefix("AIza") { return .gemini }
            if key.hasPrefix("sk-") { return .openai }
            return nil
        }.first
        return (text, true, provider)
    }

    static let keysOnly = RedactionSettings(enabled: true, emails: false, phones: false, cards: false, keys: true, ips: false)

    public static func looksLikeKey(_ text: String) -> Bool {
        Redaction.find(text, settings: keysOnly).contains { $0.kind == .key }
    }

    public static func maskingKeys(_ text: String, with mask: String = "•••") -> String {
        let found = Redaction.find(text, settings: keysOnly).filter { $0.kind == .key }
        guard !found.isEmpty else { return text }
        let out = NSMutableString(string: text)
        for item in found.reversed() { out.replaceCharacters(in: item.range, with: mask) }
        return out as String
    }

    static func holdsKey(_ value: JSONValue) -> Bool {
        switch value {
        case let .string(text): return looksLikeKey(text)
        case let .array(items): return items.contains(where: holdsKey)
        case let .object(fields): return fields.keys.contains(where: looksLikeKey) || fields.values.contains(where: holdsKey)
        case .null, .bool, .number: return false
        }
    }
}
