import Foundation

public enum FuzzyPinyin {
    public struct Pair: Identifiable, Equatable, Sendable {
        public let id: String
        public var label: String { id.replacingOccurrences(of: "-", with: " ↔ ") }
        let rules: [String]
    }

    public static let pairs: [Pair] = [
        Pair(id: "z-zh", rules: ["derive/^zh/z/", "derive/^z([^h])/zh$1/"]),
        Pair(id: "c-ch", rules: ["derive/^ch/c/", "derive/^c([^h])/ch$1/"]),
        Pair(id: "s-sh", rules: ["derive/^sh/s/", "derive/^s([^h])/sh$1/"]),
        Pair(id: "n-l", rules: ["derive/^n/l/", "derive/^l/n/"]),
        Pair(id: "f-h", rules: ["derive/^f/h/", "derive/^h/f/"]),
        Pair(id: "r-l", rules: ["derive/^r/l/", "derive/^l/r/"]),
        Pair(id: "an-ang", rules: ["derive/ang$/an/", "derive/an$/ang/"]),
        Pair(id: "en-eng", rules: ["derive/eng$/en/", "derive/en$/eng/"]),
        Pair(id: "in-ing", rules: ["derive/ing$/in/", "derive/in$/ing/"]),
        Pair(id: "ian-iang", rules: ["derive/iang$/ian/", "derive/ian$/iang/"]),
        Pair(id: "uan-uang", rules: ["derive/uang$/uan/", "derive/uan$/uang/"]),
    ]

    public static func known(_ ids: [String]) -> [String] {
        pairs.map(\.id).filter(ids.contains)
    }

    static func derivations(_ ids: [String]) -> [(pattern: String, template: String)] {
        pairs.filter { ids.contains($0.id) }.flatMap(\.rules).compactMap { rule in
            let parts = rule.dropFirst("derive/".count).split(separator: "/", omittingEmptySubsequences: false)
            return rule.hasPrefix("derive/") && parts.count == 3 ? (String(parts[0]), String(parts[1])) : nil
        }
    }

    public static let fileName = "rime_ice.custom.yaml"
    static let marker = "# Written by AllInOneIME: fuzzy pinyin (Settings → Input). Edits here are replaced."

    static func algebra(ofSchema text: String) -> [String] {
        var rules: [String] = [], inSpeller = false, inAlgebra = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let indent = line.prefix(while: { $0 == " " }).count
            let content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            if indent == 0 { inSpeller = content.hasPrefix("speller:"); inAlgebra = false; continue }
            guard inSpeller else { continue }
            if indent == 2 { inAlgebra = content.hasPrefix("algebra:"); continue }
            guard inAlgebra, content.hasPrefix("- ") else { continue }
            var rule = String(content.dropFirst(2))
            if let comment = rule.range(of: " #") { rule = String(rule[..<comment.lowerBound]) }
            rules.append(rule.trimmingCharacters(in: .whitespaces))
        }
        return rules
    }

    public static func patch(_ ids: [String], schema: String) -> String? {
        let fuzzy = pairs.filter { ids.contains($0.id) }.flatMap(\.rules)
        let own = algebra(ofSchema: schema)
        guard !fuzzy.isEmpty, !own.isEmpty else { return nil }
        let quote = { (rule: String) in "\"" + rule.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        return ([marker, "patch:", "  speller/algebra:"] + (fuzzy + own).map { "    - " + quote($0) }).joined(separator: "\n") + "\n"
    }

    public enum Outcome: Equatable, Sendable {
        case unchanged
        case written
        case removed
        case userFile
    }

    public static func apply(_ ids: [String], characters: ChineseCharacters = .simplified, scheme: PinyinScheme = .full,
                             shapeCode: ShapeCode? = nil, schema schemaURL: URL, userDir: URL) throws -> Outcome {
        try PersonalDictionaryStore(userDirectory: userDir, schema: schemaURL).applyFuzzyPinyin(ids, characters: characters, scheme: scheme,
                                                                                                 shapeCode: shapeCode)
    }
}
