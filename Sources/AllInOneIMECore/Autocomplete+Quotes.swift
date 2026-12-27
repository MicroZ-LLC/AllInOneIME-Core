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

    static func withoutOpeningQuote(_ text: Substring) -> Substring {
        text.first.map { "\"“'「`".contains($0) } == true ? text.dropFirst() : text
    }

    static func withoutClosingQuote(_ text: Substring) -> Substring {
        text.first.map { "\"”'」`".contains($0) } == true ? text.dropFirst() : text
    }

    private static func isMark(at index: Int, in text: [Character], _ open: Character, _ close: Character) -> Bool {
        guard text[index] == open || text[index] == close else { return false }
        let inAWord = index > 0 && index + 1 < text.count && text[index - 1].isLetter && text[index + 1].isLetter
        return !(open == "'" && inAWord)
    }

    static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "jr", "sr", "e.g", "i.e", "etc", "vs", "cf", "st", "approx", "inc", "ltd", "nr",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
        "tue", "wed", "thu", "fri", "bzw", "ggf", "inkl", "evtl", "mio", "mme", "sra", "ex", "ave", "mt",
    ]

    static func endsWithAbbreviation(_ text: Substring) -> Bool {
        let word = text.reversed().prefix { $0.isLetter || $0 == "." }
        return abbreviations.contains(String(word.reversed()).lowercased())
    }

    static func goesOn(behind text: Substring, before rest: Substring) -> Bool {
        let word = String(text.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "." }.reversed()).lowercased()
        let rest = rest.drop(while: \.isWhitespace), next = rest.prefix { !$0.isWhitespace }
        let first = next.first, mayGrow = next.endIndex == rest.endIndex
        if halfDays.contains(word) {
            return first?.isUppercase != true || (next.count == 1 ? mayGrow : next.prefix(2).allSatisfy(\.isUppercase))
        }
        if endsWithAbbreviation(text) || endsWithInitial(text, before: next, mayGrow: mayGrow) { return true }
        if word == "p", next == "ex." || mayGrow && "ex.".hasPrefix(next) { return true }
        if wordsBeforeANumber.contains(word) { return first?.isNumber ?? true }
        let month = next.prefix(while: \.isLetter).lowercased()
        return isDayNumber(word) && (first?.isLowercase ?? true || germanMonths.contains { $0 == month || mayGrow && $0.hasPrefix(month) })
    }

    private static let halfDays: Set<String> = ["a.m", "p.m"],
        wordsBeforeANumber: Set<String> = ["no", "nos", "p", "pp", "fig", "vol", "ca"]
    private static let germanMonths: Set<String> = [
        "januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember",
    ]

    private static func isDayNumber(_ word: String) -> Bool { (1...2).contains(word.count) && word.allSatisfy(\.isNumber) }

    private static func endsWithInitial(_ text: Substring, before next: Substring, mayGrow: Bool) -> Bool {
        guard let letter = text.last, letter.isLetter, !letter.isWide else { return false }
        if letter.lowercased() == "i", !(next.isEmpty || next.count == 1 && mayGrow || next.count == 2 && next.last == ".") { return false }
        let previous = text.dropLast().split(whereSeparator: \.isWhitespace).last ?? ""
        guard
            letter.isUppercase || next.isEmpty || next.count == 1 && mayGrow
                || [next, previous].contains(where: { $0.count == 2 && $0.last == "." })
        else { return false }
        return text.dropLast().last.map { $0.isWhitespace || ".(\"“'-".contains($0) } ?? true
    }
}
