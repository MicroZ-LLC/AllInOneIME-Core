import Foundation

extension Autocomplete {
    static func stripQuotes(_ line: String) -> String {
        let pairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("'", "'"), ("「", "」"), ("`", "`")]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for (open, close) in pairs where trimmed.count >= 2 && trimmed.first == open && trimmed.last == close {
            let inner = Array(trimmed.dropFirst().dropLast())
            guard !inner.indices.contains(where: { isMark(at: $0, in: inner, open, close) }) else { return line }
            return (line.first == " " ? " " : "") + String(inner)
        }
        return line
    }

    private static func isMark(at index: Int, in text: [Character], _ open: Character, _ close: Character) -> Bool {
        guard text[index] == open || text[index] == close else { return false }
        let inAWord = index > 0 && index + 1 < text.count && text[index - 1].isLetter && text[index + 1].isLetter
        return !(open == "'" && inAWord)
    }

    static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "jr", "sr", "e.g", "i.e", "etc", "vs", "cf", "st", "approx", "inc", "ltd", "nr",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]

    static func endsWithAbbreviation(_ text: Substring) -> Bool {
        let word = text.reversed().prefix { $0.isLetter || $0 == "." }
        return abbreviations.contains(String(word.reversed()).lowercased())
    }

    static func endsWithInitial(_ text: Substring) -> Bool {
        guard let letter = text.last, letter.isUppercase, letter != "I" else { return false }
        return text.dropLast().last.map { $0.isWhitespace || ".(\"“'-".contains($0) } ?? true
    }
}
