import Foundation

public enum SpeechWords {
    static let separator = " "
    static let longest = 600

    public static func list(from jargon: [JargonEntry]) -> String {
        var list = ""
        for term in jargon.map(\.term) where !term.contains("<|") {
            let longer = list.isEmpty ? term : list + separator + term
            if longer.count > longest { break }
            list = longer
        }
        return list
    }
}

public enum SpeechText {
    static let textMark = "<asr_text>"
    static let echoedWords = 4
    static let endings: Set<Character> = ["。", ".", "，", ","]

    public static func heard(in answer: String, words: String) -> String {
        let said = answer.range(of: textMark, options: .backwards).map { String(answer[$0.upperBound...]) } ?? answer
        return withoutTheList(said, words: words).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func withoutTheList(_ said: String, words: String) -> String {
        let terms = words.components(separatedBy: SpeechWords.separator).filter { !$0.isEmpty }
        guard terms.count >= echoedWords else { return said }
        for start in 0...(terms.count - echoedWords) {
            for separator in [SpeechWords.separator, "、", ", "] {
                let echo = terms[start..<(start + echoedWords)].joined(separator: separator)
                if let found = said.range(of: echo, options: .caseInsensitive) { return String(said[..<found.lowerBound]) }
            }
        }
        return said
    }

    public static func unfinished(_ text: String) -> String {
        guard let last = text.last, endings.contains(last) else { return text }
        return String(text.dropLast())
    }

    public static func joined(_ before: String, _ after: String) -> String {
        guard let last = before.last, let first = after.first, !last.isWhitespace, !first.isWhitespace else { return before + after }
        let latin: (Character) -> Bool = { ($0.isLetter || $0.isNumber) && !String($0).containsHan }
        return (latin(last) || ".,!?;:".contains(last)) && latin(first) ? before + " " + after : before + after
    }
}
