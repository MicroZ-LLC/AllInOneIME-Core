import Foundation

public struct OneAtInsert: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case glyph(name: String), capitals, grouped, date }
    public var text: String
    public var kind: Kind
    public var strong: Bool
    public var usageName: String
}

public enum OneAtInserts {
    public struct Query {
        public var text: String
        public var letters: String?
        public var composing: Bool
        public var chineseFirst: Bool
        public var traditional: Bool
        public var now: Date
        public var calendar: Calendar
        public var app: String?
        public var usage: CommandUsage
    }

    public static let limit = 4

    public static func rows(_ query: Query, glyphs: NamedGlyphs?) -> [OneAtInsert] {
        let typed = query.text.trimmingCharacters(in: .whitespaces)
        if let cents = AmountText.centsAskedInCapitals(typed) {
            return [capitals(cents, query), grouped(cents)].filter { $0.text != typed }
        }
        var rows = amounts(typed, query) + dates(typed, query)
        rows += named(typed, query, glyphs: glyphs)
        var seen = Set<String>()
        let ranked = rows.filter { $0.text != typed && seen.insert($0.text).inserted }.enumerated().map { offset, row in
            (
                row: row, here: query.usage.score(row.usageName, in: query.app, now: query.now),
                all: query.usage.score(row.usageName, now: query.now), offset: offset
            )
        }
        return ranked.sorted { a, b in
            if a.row.strong != b.row.strong { return a.row.strong }
            if a.here != b.here { return a.here > b.here }
            if a.all != b.all { return a.all > b.all }
            return a.offset < b.offset
        }.prefix(limit).map(\.row)
    }

    private static func amounts(_ typed: String, _ query: Query) -> [OneAtInsert] {
        guard let cents = AmountText.cents(typed) else { return [] }
        let rows = [capitals(cents, query), grouped(cents)]
        return query.chineseFirst ? rows : rows.reversed()
    }

    private static func capitals(_ cents: Int64, _ query: Query) -> OneAtInsert {
        OneAtInsert(
            text: AmountText.capitals(cents, traditional: query.traditional), kind: .capitals, strong: true,
            usageName: "insert:capitals")
    }

    private static func grouped(_ cents: Int64) -> OneAtInsert {
        OneAtInsert(text: AmountText.grouped(cents), kind: .grouped, strong: true, usageName: "insert:grouped")
    }

    private static func dates(_ typed: String, _ query: Query) -> [OneAtInsert] {
        guard
            let day = DateText.day(typed, now: query.now, calendar: query.calendar)
                ?? DateText.weekday(typed, now: query.now, calendar: query.calendar)
        else { return [] }
        let language = DateText.language(of: typed) ?? (query.chineseFirst ? .chinese : .english)
        return DateText.forms(day, in: language, calendar: query.calendar).enumerated().map { index, form in
            OneAtInsert(text: form, kind: .date, strong: true, usageName: "insert:date.\(index)")
        }
    }

    private static func named(_ typed: String, _ query: Query, glyphs: NamedGlyphs?) -> [OneAtInsert] {
        guard let glyphs else { return [] }
        var found = glyphs.find(typed)
        if query.composing, let letters = query.letters, !isWholeSyllables(letters.lowercased()) { found += glyphs.find(letters) }
        if found.contains(where: \.strong) { found.removeAll { !$0.strong } }
        return found.map { OneAtInsert(text: $0.glyph, kind: .glyph(name: $0.name), strong: $0.strong, usageName: "insert:" + $0.glyph) }
    }

    private static func isWholeSyllables(_ letters: String) -> Bool {
        let letters = Array(letters.utf8)
        var reached = [true] + Array(repeating: false, count: letters.count)
        for start in letters.indices where reached[start] {
            for end in start + 1...min(start + 6, letters.count)
            where PinyinLine.syllables.contains(String(decoding: letters[start..<end], as: UTF8.self)) {
                reached[end] = true
            }
        }
        return reached[letters.count]
    }
}
