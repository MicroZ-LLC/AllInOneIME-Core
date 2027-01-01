import Foundation

struct TypingFixText {
    var fixes: [TypingFix]
    var value: String?
    var rest: String

    init(_ raw: String) {
        let opening = raw.range(of: Autocomplete.opening, options: .literal)
        let closing = opening.flatMap { raw.range(of: Autocomplete.closing, options: .literal, range: $0.upperBound..<raw.endIndex) }
        guard let opening else {
            self.init([Around(raw[...])], continuation: "")
            return
        }
        let end = closing ?? raw.endIndex..<raw.endIndex
        let inside = raw[opening.upperBound..<end.lowerBound], startsWithATag = Self.startsWithATag(inside)
        let within = startsWithATag ? Around(inside) : Around(rest: String(inside))
        self.init(
            [Around(raw[..<opening.lowerBound]), within, Around(raw[end.upperBound...])],
            continuation: Autocomplete.opening + within.rest + raw[end])
    }

    private init(_ parts: [Around], continuation: String) {
        fixes = parts.flatMap(\.fixes)
        value = parts.flatMap(\.values).lazy.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        let told = parts.count == 3 ? parts[0].rest + continuation + parts[2].rest : parts[0].rest
        rest = Self.tags.contains(where: told.contains) ? "" : told
    }

    static func startsWithAFix(_ text: some StringProtocol) -> Bool { text.drop(while: \.isWhitespace).hasPrefix("<fix>") }

    private static func startsWithATag(_ text: some StringProtocol) -> Bool {
        startsWithAFix(text) || text.drop(while: \.isWhitespace).hasPrefix("<value>")
    }

    private static let tags = ["<fix>", "</fix>", "<value>", "</value>"]

    private struct Around {
        var fixes: [TypingFix] = []
        var values: [String] = []
        var rest: String

        init(rest: String) { self.rest = rest }

        init(_ text: Substring) {
            let (withoutFixes, told) = TypingFixText.taking("fix", from: String(text))
            (rest, values) = TypingFixText.taking("value", from: withoutFixes)
            fixes = told.map(TypingFixText.fix)
        }
    }

    private static func taking(_ tag: String, from raw: String) -> (rest: String, inside: [String]) {
        let (opening, closing) = ("<\(tag)>", "</\(tag)>")
        var (rest, inside) = (raw, [String]())
        while let start = rest.range(of: opening, options: .literal) {
            guard let end = rest.range(of: closing, options: .literal, range: start.upperBound..<rest.endIndex) else {
                return (String(rest[..<start.lowerBound]), inside)
            }
            inside.append(String(rest[start.upperBound..<end.lowerBound]))
            rest.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return (rest, inside)
    }

    private static func fix(_ told: String) -> TypingFix {
        let sides = told.replacingOccurrences(of: "->", with: "→").components(separatedBy: "→")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return sides.count == 2 ? TypingFix(wrong: sides[0], right: sides[1]) : TypingFix(wrong: "", right: "")
    }
}

public enum TypingFixLine {
    static let mark: Character = "\u{2063}"

    static func shown(_ fixes: [TypingFix], then added: String) -> String {
        let changes = fixes.map { "\(mark)\($0.wrong)\(mark)→\($0.right)" }
        return (changes + [added.trimmingCharacters(in: .whitespaces)]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    public static func struckOut(in line: String) -> [Range<String.Index>] {
        let marks = line.indices.filter { line[$0] == mark }
        return stride(from: 0, to: marks.count - 1, by: 2).map { line.index(after: marks[$0])..<marks[$0 + 1] }
    }
}
