import Foundation

extension Autocomplete {
    static let opening = "<continuation>", closing = "</continuation>"

    static func unwrapped(_ raw: String) -> String {
        var text = told(raw).replacingOccurrences(of: "\r\n", with: "\n")
        if text.contains("```") {
            text = text.split(separator: "\n", omittingEmptySubsequences: false).filter { !isFenceLine($0) }.joined(separator: "\n")
        }
        for tag in tags { text = text.replacingOccurrences(of: tag, with: "") }
        return text
    }

    static func told(_ raw: String) -> String {
        let start = raw.range(of: opening)?.upperBound
        let text = raw[(start ?? raw.startIndex)...]
        if let end = text.range(of: closing)?.lowerBound { return String(text[..<end]) }
        guard start != nil else { return begun(opening, atTheEndOf: text) > 1 ? "" : raw }
        return String(text.dropLast(begun(closing, atTheEndOf: text)))
    }

    private static func begun(_ mark: String, atTheEndOf text: Substring) -> Int {
        (1..<mark.count).last { text.hasSuffix(mark.prefix($0)) } ?? 0
    }

    public static func isEnough(_ raw: String, inForm: Bool = false) -> Bool {
        if raw.contains(closing) { return true }
        if inForm, !raw.contains(opening) { return false }
        let body = unwrapped(raw).drop { $0.isWhitespace || $0.isNewline }
        if body.contains(where: \.isNewline) { return true }
        let text = String(body)
        if sentenceEnd(in: text) != nil { return true }
        return words(in: text) > maxWords || text.filter(\.isWide).count > maxWideCharacters
    }

    private static func isFenceLine(_ line: Substring) -> Bool {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("```") else { return false }
        return line.drop { $0 == "`" }.allSatisfy { $0.isLetter || $0.isNumber || "-+_".contains($0) }
    }
}
