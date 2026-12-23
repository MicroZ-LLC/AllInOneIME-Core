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
        let start = raw.range(of: opening, options: .literal)?.upperBound
        let text = raw[(start ?? raw.startIndex)...]
        if let end = text.range(of: closing, options: .literal)?.lowerBound { return String(text[..<end]) }
        guard start != nil else { return begun(opening, atTheEndOf: text) > 1 ? "" : raw }
        return String(text.dropLast(begun(closing, atTheEndOf: text)))
    }

    static func opens(_ raw: String) -> Bool { raw.range(of: opening, options: .literal) != nil }

    private static func begun(_ mark: String, atTheEndOf text: Substring) -> Int {
        (1..<mark.count).last { text.hasSuffix(mark.prefix($0)) } ?? 0
    }

    public static func isEnough(_ answer: String, inForm: Bool = false) -> Bool {
        guard let raw = afterThoughts(answer) else { return false }
        if raw.range(of: closing, options: .literal) != nil { return true }
        if inForm, !opens(raw) { return false }
        guard let told = Self.answer(in: raw) else { return false }
        let body = told.drop { $0.isWhitespace || $0.isNewline }
        if body.contains(where: \.isNewline) { return true }
        let text = String(body)
        if let end = sentenceEnd(in: text), end < text.endIndex || begun(closing, atTheEndOf: raw[...]) > 0 || !mayGoOn(text) { return true }
        return words(in: text) > maxWords || text.filter(\.isWide).count > maxWideCharacters
    }

    private static func mayGoOn(_ text: String) -> Bool {
        text.last.map { ".?!".contains($0) } == true || text.contains { "\"“‘「『（(".contains($0) }
    }

    private static func isFenceLine(_ line: Substring) -> Bool {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("```") else { return false }
        return line.drop { $0 == "`" }.allSatisfy { $0.isLetter || $0.isNumber || "-+_".contains($0) }
    }
}
