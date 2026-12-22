import Foundation

enum AnswerLines {
    static func separatorMark(_ line: String) -> String? {
        let marks = line.filter { !$0.isWhitespace }
        guard let first = marks.first, "-*_—–".contains(first), marks.allSatisfy({ $0 == first }) else { return nil }
        return marks
    }

    static func isSeparator(_ line: String) -> Bool {
        guard let mark = separatorMark(line) else { return false }
        return mark.count >= 3
    }

    static func isBlank(_ line: String) -> Bool {
        line.allSatisfy(\.isWhitespace)
    }

    static func isOpeningLine(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.contains(where: \.isNewline) && (text.hasSuffix(":") || text.hasSuffix("："))
    }

    static func labelValue(_ line: String) -> String? {
        guard line.contains(where: { $0 == ":" || $0 == "：" }) else { return nil }
        var rest = withoutListMarker(line.drop(while: \.isWhitespace))
        let bold = rest.first == "*"
        rest = rest.drop { $0 == "*" || $0.isWhitespace }
        guard rest.prefix(5).lowercased() == "label" else { return nil }
        rest = rest.dropFirst(5).drop(while: \.isWhitespace).drop(while: \.isNumber).drop { $0 == "*" || $0.isWhitespace }
        guard let colon = rest.first, colon == ":" || colon == "：" else { return nil }
        var value = rest.dropFirst().drop { $0 == "*" || $0.isWhitespace }
        while let last = value.last, last.isWhitespace || (bold && last == "*") { value = value.dropLast() }
        return String(value)
    }

    private static func withoutListMarker(_ line: Substring) -> Substring {
        if let first = line.first, first == "-" || first == "•" { return line.dropFirst().drop(while: \.isWhitespace) }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        let rest = line.dropFirst(digits.count)
        guard (1...2).contains(digits.count), let mark = rest.first, mark == "." || mark == ")" else { return line }
        return rest.dropFirst().drop(while: \.isWhitespace)
    }
}
