import Foundation

public enum InterfaceLanguage {
    public static let builtIn = ["en", "zh-Hans"]

    public static func pick(preferred: [String], shipped: [String]) -> String {
        let shipped = shipped.filter { $0 != "Base" }
        for identifier in preferred {
            let tag = Tag(identifier)
            switch tag.language {
            case "zh":
                if tag.traditional, let hant = spelled("zh-Hant", in: shipped) { return hant }
                return spelled("zh-Hans", in: shipped) ?? "zh-Hans"
            case "en": return spelled("en", in: shipped) ?? "en"
            default:
                let candidates = tag.candidates
                let matches = Bundle.preferredLocalizations(from: shipped, forPreferences: [tag.code])
                if let match = matches.first(where: { candidates.contains(Tag($0).code.lowercased()) }) { return match }
                for candidate in candidates {
                    if let match = shipped.first(where: { Tag($0).code.lowercased() == candidate }) { return match }
                }
                if let match = shipped.first(where: { variant in
                    let other = Tag(variant)
                    return other.language == tag.language && (other.script == nil || tag.script == nil || other.script == tag.script)
                }) {
                    return match
                }
            }
        }
        return spelled("en", in: shipped) ?? "en"
    }

    public static func code(forSetting value: String?, shipped: [String]) -> String? {
        switch value {
        case nil, ""?: return nil
        case "zh"?: return spelled("zh-Hans", in: shipped) ?? "zh-Hans"
        case "en"?: return spelled("en", in: shipped) ?? "en"
        case let value?: return spelled(value, in: shipped.filter { $0 != "Base" })
        }
    }

    public static func setting(for code: String) -> String {
        switch code.lowercased() {
        case "zh-hans": return "zh"
        case "en": return "en"
        default: return code
        }
    }

    public static func current(
        setting: String?, preferred: [String] = Locale.preferredLanguages,
        app: Bundle = .main
    ) -> String {
        let shipped = shipped(in: app)
        return code(forSetting: setting, shipped: shipped) ?? pick(preferred: preferred, shipped: shipped)
    }

    public static func shipped(in app: Bundle = .main) -> [String] {
        builtIn + others(app.localizations).sorted()
    }

    static func others(_ codes: some Sequence<String>) -> [String] {
        codes.filter { code in
            code != "Base" && !builtIn.contains { $0.caseInsensitiveCompare(code) == .orderedSame }
        }
    }

    public static func isChinese(_ code: String) -> Bool {
        switch code {
        case "zh-Hans": return true
        case "en": return false
        default: return Tag(code).language == "zh"
        }
    }

    public static func isSimplifiedChinese(_ code: String) -> Bool {
        switch code {
        case "zh-Hans": return true
        case "en": return false
        default:
            let tag = Tag(code)
            return tag.language == "zh" && !tag.traditional
        }
    }

    public static func code(chinese: Bool) -> String { chinese ? "zh-Hans" : "en" }

    public static func name(_ code: String) -> String {
        let name = Locale(identifier: code).localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    static func spelled(_ code: String, in shipped: [String]) -> String? {
        let wanted = Tag(code).code.lowercased()
        return shipped.first { Tag($0).code.lowercased() == wanted }
    }

    public struct Tag {
        let code: String
        public let language: String
        public let script: String?
        public let region: String?

        public init(_ identifier: String) {
            code = identifier.utf8.contains(UInt8(ascii: "_")) ? identifier.replacingOccurrences(of: "_", with: "-") : identifier
            let parts = code.split(separator: "-").map(String.init)
            language = parts.first?.lowercased() ?? ""
            script = parts.dropFirst().first { $0.count == 4 && $0.allSatisfy(\.isLetter) }?.lowercased()
            region = parts.dropFirst().first {
                ($0.count == 2 && $0.allSatisfy(\.isLetter)) || ($0.count == 3 && $0.allSatisfy(\.isNumber))
            }?.uppercased()
        }

        public var traditional: Bool { script.map { $0 == "hant" } ?? ["TW", "HK", "MO"].contains(region ?? "") }

        var candidates: [String] {
            var candidates = [code.lowercased()]
            for parts in [[script, region], [region], [script], []] {
                let candidate = ([language] + parts.compactMap { $0 }).joined(separator: "-").lowercased()
                if !candidates.contains(candidate) { candidates.append(candidate) }
            }
            return candidates
        }
    }
}
