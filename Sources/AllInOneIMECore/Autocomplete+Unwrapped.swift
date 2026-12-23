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

    static let joiningWords: Set<String> = ["and", "&", "or", "to", "/", "…", "...", "和", "与", "及", "到", "、"]

    static func pastTheNaming(_ raw: String) -> String? {
        guard let first = raw.range(of: opening, options: .literal)?.lowerBound,
              raw[..<first].contains(where: { $0.isLetter || $0.isNumber }) else { return raw }
        var rest = raw[first...]
        while let start = rest.range(of: opening, options: .literal)?.upperBound {
            guard let end = rest[start...].range(of: closing, options: .literal) else { return nil }
            guard joiningWords.contains(rest[start..<end.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()) else { return String(rest) }
            rest = rest[end.upperBound...]
        }
        return nil
    }

    public static func isEnough(_ answer: String, inForm: Bool = false, before: String = "") -> Bool {
        guard let raw = afterThoughts(answer).flatMap({ inForm ? pastTheNaming($0) : $0 }) else { return false }
        if raw.range(of: closing, options: .literal) != nil { return true }
        if inForm, !opens(raw) { return false }
        guard let told = Self.answer(in: raw) else { return false }
        let body = told.drop { $0.isWhitespace || $0.isNewline }
        if body.contains(where: \.isNewline) { return true }
        guard let text = behindTheEcho(String(body), before: before) else { return false }
        if let end = sentenceEnd(in: text), end < text.endIndex || begun(closing, atTheEndOf: raw[...]) > 0 || !mayGoOn(text) { return true }
        return words(in: text) > maxWords || text.filter(\.isWide).count > maxWideCharacters
    }

    private static func behindTheEcho(_ text: String, before: String) -> String? {
        let there = before.suffix(200)
        guard text.count >= 3, there.contains(text.prefix(8)) else { return text }
        return there.contains(text) ? nil : String(droppingEcho(text, before: before).drop { $0 == " " })
    }

    private static func mayGoOn(_ text: String) -> Bool {
        text.last.map { ".?!…\"'”’」』）)]".contains($0) } == true || text.contains { "\"“‘「『（(".contains($0) }
    }

    private static func isFenceLine(_ line: Substring) -> Bool {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("```") else { return false }
        return line.drop { $0 == "`" }.allSatisfy { $0.isLetter || $0.isNumber || "-+_".contains($0) }
    }
}
