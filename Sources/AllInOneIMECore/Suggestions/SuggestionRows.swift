import Foundation

struct SuggestionRow: Equatable {
    var text: String
    var comment: String
    var insertion: String
    var replaces = false
    var caretBack = 0
    var plainInsertion: String?
    var completion: String
    var typed: String
    var pick: SuggestionPick?
    var source: String
    var madeAt: Date?

    func put(ranges: Bool) -> (text: String, replacing: Bool) {
        if replaces, ranges { return (insertion, true) }
        return (String((ranges ? insertion : plainInsertion ?? insertion).dropFirst(typed.count)), false)
    }

    func rest(ranges: Bool) -> String { put(ranges: ranges).text }

    func isSame(as other: SuggestionRow) -> Bool {
        pick == other.pick && source == other.source && text == other.text && completion == other.completion
    }
}

struct CompletionItems: Sendable {
    let items: [CompletionItem]
    let lowered: [String]
    let positions: [String: Int]
    let firsts: [Bool]

    private let bytes: [UInt8]
    private let starts: [Int]

    init(_ items: [CompletionItem]) {
        self.items = items
        lowered = items.map { $0.match.lowercased() }
        var positions: [String: Int] = [:]
        positions.reserveCapacity(items.count)
        var firsts: [Bool] = []
        firsts.reserveCapacity(items.count)
        var bytes: [UInt8] = []
        var starts: [Int] = []
        starts.reserveCapacity(items.count + 1)
        for (index, match) in lowered.enumerated() {
            let first = positions[match] == nil
            if first { positions[match] = index }
            firsts.append(first)
            starts.append(bytes.count)
            bytes += match.utf8
        }
        starts.append(bytes.count)
        (self.positions, self.firsts, self.bytes, self.starts) = (positions, firsts, bytes, starts)
    }

    var count: Int { items.count }

    func next(answering token: String, _ source: CompletionSource, from start: Int) -> Int? {
        var found: Int?
        each(answering: token, source, from: start) { index in
            found = index
            return false
        }
        return found
    }

    func each(answering token: String, _ source: CompletionSource, from start: Int = 0, _ visit: (Int) -> Bool) {
        guard start < items.count else { return }
        if source.compare == .exact {
            guard let first = positions[token] else { return }
            guard positions.count < items.count else {
                if first >= start { _ = visit(first) }
                return
            }
            for index in max(first, start)..<items.count where lowered[index] == token {
                guard visit(index) else { return }
            }
            return
        }
        let wanted = Array(token.utf8)
        guard wanted.allSatisfy({ $0 < 0x80 }) else {
            for index in start..<items.count where PluginRows.matches(lowered[index], token, source) {
                guard visit(index) else { return }
            }
            return
        }
        bytes.withUnsafeBufferPointer { bytes in
            starts.withUnsafeBufferPointer { starts in
                wanted.withUnsafeBufferPointer { wanted in
                    var index = start
                    while index < items.count {
                        let from = starts[index], length = starts[index + 1] - from
                        var same = length >= wanted.count
                        var offset = 0
                        while same, offset < wanted.count {
                            same = bytes[from + offset] == wanted[offset]
                            offset += 1
                        }
                        if same, length == wanted.count || bytes[from + wanted.count] < 0x80 || lowered[index].hasPrefix(token) {
                            guard visit(index) else { return }
                        }
                        index += 1
                    }
                }
            }
        }
    }
}

enum PluginRows {
    static func afterPrefix(_ token: String, _ source: CompletionSource) -> String? {
        let normalized = SuggestionsToken.normalized(token)
        guard let prefix = source.prefix else {
            guard normalized.allSatisfy({ $0.isASCII && $0.isNumber }), normalized.count >= max(source.minChars, 1) else { return nil }
            return normalized
        }
        guard normalized.lowercased().hasPrefix(prefix.lowercased()) else { return nil }
        let after = String(normalized.dropFirst(prefix.count))
        return after.count >= source.minChars ? after : nil
    }

    static func matches(_ match: String, _ lowered: String, _ source: CompletionSource) -> Bool {
        source.compare == .exact ? match == lowered : match.hasPrefix(lowered)
    }

    static func count(_ items: CompletionItems, answering lowered: String, _ source: CompletionSource, upTo limit: Int) -> Int {
        var count = 0
        guard limit > 0 else { return 0 }
        items.each(answering: lowered, source) { _ in
            count += 1
            return count < limit
        }
        return count
    }

    static func templates(_ source: CompletionSource, _ appClass: SuggestionsAppClass, insert: SuggestionsInsert = .source) -> [String]? {
        let chosen: CompletionInsert.Templates
        switch appClass {
        case .ordinary, .none: chosen = source.insert.default
        case .chat: chosen = source.insert.chat ?? source.insert.default
        case .codeEditor:
            guard (source.insert.terminal ?? source.insert.default) != .off else { return nil }
            chosen = source.insert.terminal ?? .templates(["{match}"])
        }
        if case let .templates(list) = chosen { return insert.templates ?? list }
        return nil
    }

    static let maxTried = 100

    static func rows(
        _ token: String, key: CompletionSourceKey, source: CompletionSource, lists: [CompletionItems],
        madeAt: Date?, appClass: SuggestionsAppClass, insert: SuggestionsInsert = .source, replacing: Bool = false,
        picked: Set<String> = [], limit: Int? = nil, in t: InterfaceWords
    ) -> [SuggestionRow] {
        guard
            let maker = RowMaker(
                token, key: key, source: source, madeAt: madeAt, appClass: appClass, insert: insert,
                replacing: replacing, in: t)
        else { return [] }
        var rows: [SuggestionRow] = []
        var places: [(list: Int, index: Int)] = []
        rows.reserveCapacity(min(limit ?? 16, 16))
        var tried = 0
        maker.each(in: lists) { number, index, item in
            if picked.contains(item.match) { return true }
            tried += 1
            if let row = maker.row(item) {
                rows.append(row)
                places.append((number, index))
            }
            guard let limit else { return true }
            return rows.count < limit && tried < maxTried
        }
        let others = rows.count
        for match in picked {
            let key = match.lowercased()
            guard matches(key, maker.lowered, source),
                let (number, index) = lists.enumerated().lazy.compactMap({ number, list in list.positions[key].map { (number, $0) } })
                    .first,
                lists[number].items[index].match == match, let row = maker.row(lists[number].items[index])
            else { continue }
            rows.append(row)
            places.append((number, index))
        }
        guard rows.count > others else { return rows }
        return places.indices.sorted { (places[$0].list, places[$0].index) < (places[$1].list, places[$1].index) }.map { rows[$0] }
    }

    struct RowMaker {
        let token: String
        let lowered: String
        let key: CompletionSourceKey
        let source: CompletionSource
        let templates: [[CompletionTemplate.Part]]
        let matchOnly: Bool
        let replacing: Bool
        let title: String
        let madeAt: Date?

        init?(
            _ token: String, key: CompletionSourceKey, source: CompletionSource, madeAt: Date?, appClass: SuggestionsAppClass,
            insert: SuggestionsInsert = .source, replacing: Bool = false, in t: InterfaceWords
        ) {
            guard let templates = PluginRows.templates(source, appClass, insert: insert) else { return nil }
            (self.token, self.key, self.source, self.madeAt, self.replacing) = (token, key, source, madeAt, replacing)
            lowered = SuggestionsToken.normalized(token).lowercased()
            self.templates = templates.compactMap(CompletionTemplate.parts)
            matchOnly = self.templates == [[.variable("match")]]
            title = source.title.text(in: t)
        }

        func insertion(_ item: CompletionItem) -> (text: String, replaces: Bool, plain: String?)? {
            if matchOnly { return (item.match, false, nil) }
            var replacement: String?
            for parts in templates {
                guard let filled = CompletionTemplate.fill(template: parts, with: item) else { continue }
                if SuggestionsToken.normalized(filled).lowercased().hasPrefix(lowered) {
                    return replacement.map { ($0, true, filled) } ?? (filled, false, nil)
                }
                if replacing, replacement == nil, !filled.trimmingCharacters(in: .whitespaces).isEmpty { replacement = filled }
            }
            return replacement.map { ($0, true, nil) }
        }

        func row(_ item: CompletionItem) -> SuggestionRow? {
            guard let put = insertion(item) else { return nil }
            let (text, comment) = shown(item)
            return SuggestionRow(
                text: text, comment: comment, insertion: put.text, replaces: put.replaces,
                plainInsertion: put.replaces ? put.plain ?? token : nil, completion: item.match, typed: token,
                pick: SuggestionPick(plugin: key.plugin, source: key.source, match: item.match),
                source: title, madeAt: madeAt)
        }

        func each(in lists: [CompletionItems], _ visit: (Int, Int, CompletionItem) -> Bool) {
            var going = true
            for (number, list) in lists.enumerated() where going {
                list.each(answering: lowered, source) { index in
                    guard list.firsts[index],
                        number == 0 || !lists[..<number].contains(where: { $0.positions[list.lowered[index]] != nil })
                    else { return true }
                    going = visit(number, index, list.items[index])
                    return going
                }
            }
        }
    }

    static func shown(_ item: CompletionItem) -> (text: String, comment: String) {
        let title = item.title ?? ""
        if !title.isEmpty, title.lowercased().hasPrefix(item.match.lowercased()) {
            return (title, item.subtitle ?? "")
        }
        let subtitle = item.subtitle ?? ""
        return (item.match, title.isEmpty ? subtitle : subtitle.isEmpty ? title : title + " · " + subtitle)
    }
}

enum Frecency {
    static let decay = 0.9
    static let window = 500

    static func scores(_ picks: [SuggestionPick]) -> [SuggestionPick: Double] {
        var scores: [SuggestionPick: Double] = [:]
        var weight = 1.0
        for pick in picks.suffix(window).reversed() {
            scores[pick, default: 0] += weight
            weight *= decay
        }
        return scores
    }

    static func ordered(_ rows: [SuggestionRow], picks: [SuggestionPick]) -> [SuggestionRow] {
        ordered(rows, scores: scores(picks))
    }

    static func ordered(_ rows: [SuggestionRow], scores: [SuggestionPick: Double]) -> [SuggestionRow] {
        guard !scores.isEmpty else { return rows }
        let picked = rows.enumerated().compactMap { index, row -> (Int, Double)? in
            row.pick.flatMap { scores[$0] }.map { (index, $0) }
        }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.map(\.0)
        let first = Set(picked)
        return picked.map { rows[$0] } + rows.indices.filter { !first.contains($0) }.map { rows[$0] }
    }
}

enum CodingRows {
    static let minChars = 2
    static let minWordLength = 4
    static let scanned = 20_000

    static func expand(_ body: String, toFirstStop: Bool = true) -> (text: String, caretBack: Int) {
        let parts = snippetParts(body)
        let first =
            toFirstStop
            ? parts.lazy.compactMap { part -> Int? in
                if case let .stop(number, _) = part { return number } else { return nil }
            }.first.flatMap { $0 > 0 ? $0 : nil } : nil
        var out = ""
        var (atFirst, atZero): (Int?, Int?) = (nil, nil)
        for part in parts {
            switch part {
            case let .text(text):
                out += text
            case let .stop(number, _) where number == first:
                if atFirst == nil { atFirst = out.utf16.count }
            case let .stop(number, text):
                if number == 0 { atZero = out.utf16.count }
                out += text
            }
        }
        return (out, (atFirst ?? atZero).map { out.utf16.count - $0 } ?? 0)
    }

    enum SnippetPart: Equatable {
        case text(String)
        case stop(Int, String)
    }

    static func snippetParts(_ body: String) -> [SnippetPart] {
        var parts: [SnippetPart] = []
        var out = ""
        func stop(_ number: String, _ text: String) {
            if !out.isEmpty { parts.append(.text(out)) }
            out = ""
            parts.append(.stop(Int(number) ?? .max, text))
        }
        let characters = Array(body)
        var index = 0
        func digits(from start: Int) -> (String, Int) {
            var end = start
            while end < characters.count, characters[end].isASCII, characters[end].isNumber { end += 1 }
            return (String(characters[start..<end]), end)
        }
        while index < characters.count {
            let character = characters[index]
            guard character == "$", index + 1 < characters.count else {
                out.append(character)
                index += 1
                continue
            }
            let next = characters[index + 1]
            if next.isASCII, next.isNumber {
                let (number, end) = digits(from: index + 1)
                stop(number, "")
                index = end
            } else if next == "{" {
                let (number, end) = digits(from: index + 2)
                guard !number.isEmpty, end < characters.count, characters[end] == "}" || characters[end] == ":" else {
                    out.append(character)
                    index += 1
                    continue
                }
                var close = end
                if characters[end] == ":" {
                    close = characters[end...].firstIndex(of: "}") ?? characters.count
                }
                stop(number, characters[end] == ":" ? String(characters[(end + 1)..<min(close, characters.count)]) : "")
                index = min(close + 1, characters.count)
            } else {
                out.append(character)
                index += 1
            }
        }
        if !out.isEmpty { parts.append(.text(out)) }
        return parts
    }

    static func words(_ text: FieldText) -> [String] {
        let before = Array(text.before.suffix(scanned)), after = Array(text.after.prefix(scanned))
        var counts: [String: (count: Int, distance: Int)] = [:]
        func note(_ word: ArraySlice<Character>, distance: Int) {
            guard word.count >= minWordLength, let first = word.first, !first.isNumber else { return }
            let key = String(word)
            let old = counts[key] ?? (0, Int.max)
            counts[key] = (old.count + 1, min(old.distance, distance))
        }
        var index = before.count - 1
        while index >= 0, SuggestionsToken.isIdentifierCharacter(before[index]) { index -= 1 }
        let typedStart = index + 1
        let typedEnd = after.firstIndex { !SuggestionsToken.isIdentifierCharacter($0) } ?? after.count
        var end = typedStart
        for position in stride(from: typedStart - 1, through: 0, by: -1) where !SuggestionsToken.isIdentifierCharacter(before[position]) {
            note(before[(position + 1)..<end], distance: before.count - position - 1)
            end = position
        }
        note(before[..<end], distance: before.count)
        var start = typedEnd
        for position in typedEnd..<after.count where !SuggestionsToken.isIdentifierCharacter(after[position]) {
            note(after[start..<position], distance: start)
            start = position + 1
        }
        note(after[start...], distance: start)
        return counts.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.value.distance < $1.value.distance }
            .map(\.key)
    }

    static func indent(_ before: String) -> String {
        let line = before.lastIndex(where: \.isNewline).map { before[before.index(after: $0)...] } ?? before[...]
        return String(line.prefix { $0 == " " || $0 == "\t" })
    }

    static func indented(_ body: String, by indent: String) -> String {
        guard !indent.isEmpty else { return body }
        var out = ""
        for character in body {
            out.append(character)
            if character.isNewline { out += indent }
        }
        return out
    }

    static func rows(
        _ identifier: String, pack: CodingLanguagePack?, words: [String], indent: String = "",
        appClass: SuggestionsAppClass, in t: InterfaceWords
    ) -> [SuggestionRow] {
        guard identifier.count >= minChars else { return [] }
        let code = appClass == .codeEditor
        var snippets: [(row: SuggestionRow, title: String?)] = []
        var byInsertion = Set<String>()
        if let pack {
            for snippet in pack.snippets where snippet.trigger.hasPrefix(identifier) {
                let body = indented(snippet.body, by: indent)
                let plain = expand(body, toFirstStop: false)
                guard plain.text.hasPrefix(identifier) else { continue }
                var (text, caretBack) = expand(body)
                if !text.hasPrefix(identifier) { (text, caretBack) = plain }
                let (insertion, back, other) = code ? (snippet.trigger, 0, nil) : (text, caretBack, plain.text == text ? nil : plain.text)
                guard byInsertion.insert(insertion + "\u{0}\(back)\u{0}" + (other ?? "")).inserted else { continue }
                let title = snippet.title.flatMap { $0 == snippet.trigger ? nil : $0 }
                let pick = SuggestionPick(
                    plugin: "", source: pack.language, match: "snippet:\(snippet.trigger):\(snippet.title ?? snippet.body)")
                snippets.append(
                    (
                        SuggestionRow(
                            text: snippet.trigger, comment: "", insertion: insertion, caretBack: back,
                            plainInsertion: other, completion: snippet.trigger, typed: identifier, pick: pick,
                            source: pack.title), title
                    ))
            }
        }
        let snippetWord = t.tr("代码片段", "snippet")
        var rows = snippets.map { snippet in
            var row = snippet.row
            row.comment = snippet.title ?? snippetWord
            return row
        }
        var keywords = Set<String>()
        if let pack {
            let lists = [(pack.keywords, t.tr("关键字", "keyword")), (pack.builtins ?? [], t.tr("内置", "built-in"))]
            for (list, comment) in lists {
                for keyword in list where keyword.hasPrefix(identifier) && keyword != identifier {
                    guard keywords.insert(keyword).inserted else { continue }
                    rows.append(
                        SuggestionRow(
                            text: keyword, comment: comment, insertion: keyword, completion: keyword, typed: identifier,
                            pick: SuggestionPick(plugin: "", source: pack.language, match: keyword), source: pack.title))
                }
            }
        }
        let fieldWords = t.tr("这个字段里的词", "Words in this field")
        for word in words where word.hasPrefix(identifier) && word != identifier && !keywords.contains(word) {
            rows.append(
                SuggestionRow(
                    text: word, comment: "", insertion: word, completion: word, typed: identifier, pick: nil,
                    source: fieldWords))
        }
        return rows
    }
}
