import Foundation

enum ScriptAnswer: Equatable {
    case draft(ScriptDraft)
    case keep
    case cannot(String)

    struct Problem: Error, Equatable { var reason: String }

    static let longestSource = 4200
    static let mostHosts = 3
    static let mostTries = 3
    static let icons = [
        "wand.and.stars", "calendar", "clock", "video", "number", "percent", "dollarsign", "ruler", "scalemass", "thermometer",
        "textformat", "list.bullet", "link", "envelope", "phone", "person", "cart", "globe", "magnifyingglass", "chart.bar",
        "doc.text", "tag", "map", "cloud.sun", "book", "terminal",
    ]

    private static let keys: Set<String> = ["name", "title", "icon", "hosts", "tries"]

    static func read(_ text: String, typesLatin: Bool) throws -> ScriptAnswer {
        let (head, source) = try parts(of: text)
        let fields = try object(head)
        if fields["keep"] == .bool(true) { return .keep }
        if case let .string(reason)? = fields["cannot"] {
            guard !ScriptIdea.trimmed(reason).isEmpty else { throw Problem(reason: "cannot must say why") }
            return .cannot(String(ScriptIdea.trimmed(reason).prefix(300)))
        }
        if let unknown = fields.keys.sorted().first(where: { !keys.contains($0) }) {
            throw Problem(reason: "the JSON has a key that doesn't exist: \(unknown.prefix(40))")
        }
        guard let source else { throw Problem(reason: "there is no complete ```js block after the JSON") }
        let hosts = try hosts(fields["hosts"])
        try check(source, hosts: hosts)
        var manifest = PluginManifest(
            name: try name(fields["name"]), version: "1.0.0", type: .script, summary: try title(fields["title"]),
            script: ScriptDraft.scriptFile, hosts: hosts, ascii: typesLatin)
        if case let .string(icon)? = fields["icon"], icons.contains(icon) { manifest.icon = icon }
        return .draft(ScriptDraft(manifest: manifest, source: source, tries: try tries(fields["tries"])))
    }

    private static func parts(of text: String) throws -> (head: String, source: String?) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        func fence(_ line: String) -> String { line.trimmingCharacters(in: .whitespaces).lowercased() }
        func opensScript(_ line: String) -> Bool { ["```js", "```javascript"].contains(fence(line)) }
        guard let open = lines.firstIndex(where: opensScript) else {
            return (text, nil)
        }
        let head = lines[..<open].joined(separator: "\n")
        let body = lines[(open + 1)...]
        guard let close = body.firstIndex(where: { fence($0) == "```" }) else { return (head, nil) }
        guard !body[close...].contains(where: opensScript) else {
            throw Problem(reason: "there is more than one ```js block: give one script")
        }
        return (head, body[..<close].joined(separator: "\n") + "\n")
    }

    private static func object(_ head: String) throws -> [String: AIConfig.JSONValue] {
        guard let object = AIConfig.onlyObject(in: head),
            case let .object(fields)? = try? JSONDecoder().decode(AIConfig.JSONValue.self, from: Data(object.utf8))
        else { throw Problem(reason: "the answer must start with one JSON object") }
        return fields
    }

    private static func name(_ value: AIConfig.JSONValue?) throws -> String {
        guard case let .string(name)? = value, PluginLibrary.isValidName(name) else {
            throw Problem(reason: "name must be 1 to 24 lowercase letters and digits, a letter first")
        }
        return name
    }

    private static func title(_ value: AIConfig.JSONValue?) throws -> LocalizedText {
        guard case let .object(fields)? = value, Set(fields.keys).isSubset(of: ["en", "zh"]),
            case let .string(en)? = fields["en"], case let .string(zh)? = fields["zh"],
            [en, zh].allSatisfy(isPlainTitle)
        else { throw Problem(reason: "title must be {\"en\": …, \"zh\": …}, each at most 60 characters") }
        return LocalizedText(en: ScriptIdea.trimmed(en), zh: ScriptIdea.trimmed(zh))
    }

    private static func isPlainTitle(_ title: String) -> Bool {
        let title = ScriptIdea.trimmed(title)
        let odd: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
        return (1...60).contains(title.utf16.count) && !title.unicodeScalars.contains { odd.contains($0.properties.generalCategory) }
    }

    private static func hosts(_ value: AIConfig.JSONValue?) throws -> [String] {
        guard let value else { return [] }
        guard let hosts = value.strings, hosts.count <= mostHosts, hosts.allSatisfy(isPublicHost) else {
            throw Problem(reason: "hosts must be at most \(mostHosts) plain public host names, such as api.example.com")
        }
        return Array(Set(hosts)).sorted()
    }

    static func isPublicHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        guard labels.count >= 2, host.count <= 253, let last = labels.last, last.allSatisfy(\.isLetter) || last.hasPrefix("xn--") else {
            return false
        }
        guard !["local", "localhost", "internal", "lan", "home", "arpa"].contains(String(last)) else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-") && label.allSatisfy(allowed.contains)
        }
    }

    private static func tries(_ value: AIConfig.JSONValue?) throws -> [String] {
        guard let value else { return [] }
        guard let tries = value.strings else { throw Problem(reason: "tries must be a list of texts") }
        return Array(tries.map(ScriptIdea.trimmed).filter { !$0.isEmpty && !ScriptIdea.isTooLong($0) }.prefix(mostTries))
    }

    private static func check(_ source: String, hosts: [String]) throws {
        guard source.utf16.count <= longestSource else {
            throw Problem(reason: "the script is longer than \(longestSource) characters: write a shorter one")
        }
        let fetches = source.range(of: #"\bfetch\s*\("#, options: .regularExpression) != nil
        if fetches, hosts.isEmpty { throw Problem(reason: "the script calls fetch, but hosts is empty") }
        if !fetches, !hosts.isEmpty { throw Problem(reason: "hosts lists a host, but the script never calls fetch") }
    }
}
