import Foundation

extension Autocomplete {
    static let opening = "<continuation>", closing = "</continuation>"

    static func unwrapped(_ raw: String) -> String {
        var text = told(raw).replacingOccurrences(of: "\r\n", with: "\n")
        if text.contains("```") {
            text = text.split(separator: "\n", omittingEmptySubsequences: false).map { isFenceLine($0) ? "" : $0 }.joined(separator: "\n")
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

    static let wordsToGive = "the words that come right after the caret"

    private static let joiningWords: Set<String> = [
        "", "and", "or", "to", "und", "et", "y", "e", "と", "和", "与", "與", "及", "到", wordsToGive,
    ]

    static func onlyJoins(_ text: String) -> Bool {
        !text.allSatisfy(\.isWhitespace) && joiningWords.contains(text.trimmingCharacters(in: .alphanumerics.inverted).lowercased())
    }

    static func pastTheNaming(_ raw: String) -> String? {
        guard let first = raw.range(of: opening, options: .literal)?.lowerBound,
            raw[..<first].split(whereSeparator: \.isNewline).contains(where: { line in
                !isFenceLine(line) && line.contains { $0.isLetter || $0.isNumber }
            })
        else { return raw }
        var rest = raw[first...]
        while let end = rest.range(of: closing, options: .literal) {
            if let start = rest[..<end.lowerBound].range(of: opening, options: [.literal, .backwards]),
                !onlyJoins(String(rest[start.upperBound..<end.lowerBound]))
            {
                return String(rest[start.lowerBound...])
            }
            rest = rest[end.upperBound...]
        }
        return nil
    }

    public static func isEnough(_ answer: String, inForm: Bool = false, before: String = "") -> Bool {
        guard let raw = afterThoughts(answer).flatMap({ inForm ? pastTheNaming($0) : $0 }) else { return false }
        if raw.range(of: closing, options: .literal) != nil { return true }
        if inForm, !opens(raw) || holdsAThoughtsTag(raw) { return false }
        guard let told = Self.answer(in: raw), let text = behindTheEcho(told, before: before) else { return false }
        if text.contains(where: \.isNewline) { return true }
        if let end = sentenceEnd(in: text), end < text.endIndex || begun(closing, atTheEndOf: raw[...]) > 0 || !mayGoOn(told) {
            return true
        }
        return words(in: text) > maxWords || text.filter(\.isWide).count > maxWideCharacters
    }

    static func firstLine(of text: String) -> Substring? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        return first > 0 && startsAListItem(lines[first]) ? nil : lines[first]
    }

    private static func startsAListItem(_ line: Substring) -> Bool {
        let line = line.drop(while: \.isWhitespace), number = line.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let rest = line.dropFirst(number.count), isANumber = !number.isEmpty && number.allSatisfy(\.isNumber)
        guard number.count < 2 || number.count == 2 && isANumber, let mark = rest.first else { return false }
        if isANumber, mark == "、" { return true }
        return (number.isEmpty ? "-*•·" : ".)").contains(mark) && rest.dropFirst().first?.isWhitespace ?? true
    }

    private static func behindTheEcho(_ told: String, before: String) -> String? {
        let text = String(told.drop(while: \.isWhitespace)), said = withoutOpeningQuote(text[...])
        if !said.isEmpty, before.suffix(200).map(folded).joined().contains(said.map(folded).joined()) { return nil }
        let rest = droppingEcho(text, before: before)
        return rest.count < text.count ? String(rest.drop(while: \.isWhitespace)) : text
    }

    static func droppingEcho(_ line: String, before: String) -> String {
        let answer = line.drop { $0 == " " }, candidate = withoutOpeningQuote(answer)
        let tail = before.suffix(200).map(folded), said = candidate.prefix(tail.count).map(folded)
        guard
            let length = (1...max(1, said.count)).reversed().first(where: {
                isEcho(said, $0, of: tail, next: candidate.dropFirst($0).first)
            })
        else { return line }
        return String(answer.count == candidate.count ? candidate.dropFirst(length) : withoutClosingQuote(candidate.dropFirst(length)))
    }

    private static func folded(_ character: Character) -> String { character == "’" ? "'" : character.lowercased() }

    private static func isEcho(_ said: [String], _ length: Int, of tail: [String], next: Character?) -> Bool {
        guard length <= said.count, tail.suffix(length).elementsEqual(said.prefix(length)) else { return false }
        let text = said.prefix(length).joined()
        if length >= 8 || text.filter(\.isWide).count >= 3 || length == 2 && text.last.map("。！？".contains) == true { return true }
        guard length >= 4, next == " ", text.allSatisfy({ $0.isASCII && $0.isLetter || $0 == "'" }), !doubled.contains(text) else {
            return false
        }
        return tail.dropLast(length).last?.last.map { !$0.isLetter && !$0.isNumber } ?? true
    }

    private static let doubled: Set<String> = ["that", "very", "really", "much", "long", "over", "again", "never"]

    static func behindRepeatedLines(_ text: String, before: String) -> String {
        let said = text.drop(while: \.isWhitespace),
            rest = said.contains(where: \.isNewline) ? droppingEcho(String(said), before: before) : text
        return said.dropLast(rest.count).contains(where: \.isNewline) ? rest : text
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
