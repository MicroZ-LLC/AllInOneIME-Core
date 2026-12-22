import Foundation

private let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

public struct NamedGlyphs: Sendable {
    public struct Found: Equatable, Sendable {
        public var glyph: String
        public var name: String
        public var strong: Bool
    }

    private struct Entry: Sendable {
        var section: Int
        var named: [String] = []
        var also: [String] = []
    }

    private static let widest = 8
    private static let withoutWordGaps: Set<String> = ["zh", "zh_Hant"]

    private var entries: [String: Entry] = [:]
    private var ours: [String: [String]] = [:]
    private var names: [String: [Int: String]] = [:]
    private var languages: [(name: String, letters: Set<Character>)] = [("", [])]

    public init(table: String, own: String) {
        var section = 0
        for line in table.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else {
                if line.hasPrefix("#") {
                    section += 1
                    languages.append((String(line.dropFirst()), []))
                }
                continue
            }
            let term = String(parts[0])
            languages[section].letters.formUnion(term)
            var entry = entries[term] ?? Entry(section: section)
            for word in parts[1].split(separator: " ") {
                guard word.hasPrefix("="), word.count > 1 else {
                    Self.add(String(word), to: &entry.also)
                    continue
                }
                let glyph = String(word.dropFirst())
                if names[glyph]?[section] == nil { names[glyph, default: [:]][section] = term }
                if entry.section == section {
                    Self.add(glyph, to: &entry.named)
                } else {
                    Self.add(glyph, to: &entry.also)
                }
            }
            entries[term] = entry
        }
        for line in own.split(whereSeparator: \.isNewline) {
            let tab = line.firstIndex(of: "\t")
            guard let cut = tab ?? line.firstIndex(of: " ") else { continue }
            let glyphs = line[line.index(after: cut)...].split(separator: " ").map(String.init)
            ours[Self.key(String(line[..<cut]))] = glyphs
        }
    }

    private static func add(_ glyph: String, to list: inout [String]) {
        if !list.contains(glyph) { list.append(glyph) }
    }

    private static func key(_ term: String) -> String {
        AmountText.halfWidth(term.trimmingCharacters(in: .whitespaces)).lowercased()
    }

    public func find(_ term: String) -> [Found] {
        let term = Self.key(term)
        let entry = entries[term]
        let own = ours[term] ?? []
        let section = entry?.section ?? languages.firstIndex { language in term.allSatisfy(language.letters.contains) } ?? 0
        func found(_ glyph: String, strong: Bool) -> Found {
            let known = names[glyph]
            let name = known?[section] ?? known?.min { $0.key < $1.key }?.value ?? term
            return Found(glyph: glyph, name: name, strong: strong)
        }
        var rows = own.map { found($0, strong: true) }
        guard let entry else { return rows }
        var seen = Set(own)
        let begun = Self.withoutWordGaps.contains(languages[section].name) ? [] : Self.begun(by: term, among: entry.also) { names[$0]?[section]?.lowercased() }
        rows += (entry.named + begun).filter { seen.insert($0).inserted }.map { found($0, strong: true) }
        guard own.count == 1 || Set(entry.named + entry.also).count <= Self.widest else { return rows }
        rows += entry.also.filter { seen.insert($0).inserted }.map { found($0, strong: false) }
        return rows
    }

    private static func begun(by term: String, among glyphs: [String], name: (String) -> String?) -> [String] {
        let names = glyphs.map { " " + (name($0) ?? "") + " " }
        guard names.contains(where: { $0.contains(" " + term + " ") }) else { return [] }
        return zip(glyphs, names).filter { $0.1.contains(" " + term) }.map(\.0)
    }

    private static let shared = Locked<NamedGlyphs?>(initialState: nil)

    public static var loaded: NamedGlyphs? { shared.withLock { $0 } }

    public static func load() {
        guard loaded == nil else { return }
        guard let table = text("NamedGlyphs"), let own = text("NamedGlyphsOwn") else {
            return log.error("NamedGlyphs.txt and NamedGlyphsOwn.txt aren't in the core's resources: no glyphs found by name")
        }
        let glyphs = NamedGlyphs(table: table, own: own)
        shared.withLock { $0 = $0 ?? glyphs }
    }

    private static func text(_ name: String) -> String? {
        CoreResources.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}
