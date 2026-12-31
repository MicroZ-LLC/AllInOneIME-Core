import Foundation

struct TypingFixText {
    var fixes: [TypingFix]
    var value: String?
    var rest: String

    init(_ raw: String) {
        let (withoutFixes, told) = Self.taking("fix", from: raw)
        let (withoutValues, values) = Self.taking("value", from: withoutFixes)
        fixes = told.map(Self.fix)
        value = values.first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        rest = withoutValues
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
