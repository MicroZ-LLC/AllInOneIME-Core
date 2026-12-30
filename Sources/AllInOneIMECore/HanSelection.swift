import Foundation

public enum HanSelection: Equatable, Sendable {
    public static let longestWord = 4
    public static let longestSentence = 100

    case word(String)
    case sentence([String])

    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.containsHan, text.count <= Self.longestSentence else { return nil }
        if text.count <= Self.longestWord, Self.isHan(text) {
            self = .word(text)
        } else {
            self = .sentence(Self.pieces(of: text))
        }
    }

    static func isHan(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.count == text.count && text.unicodeScalars.allSatisfy(\.properties.isIdeographic)
    }

    private static func words(in text: String) -> [Range<String.Index>] {
        #if canImport(Darwin)
        var words: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, _ in words.append(range)
        }
        return words
        #else
        return text.indices.filter { isHan(String(text[$0])) }.map { $0..<text.index(after: $0) }
        #endif
    }

    static func pieces(of text: String) -> [String] {
        var pieces: [String] = [], singles = "", end = text.startIndex
        func close() {
            if !singles.isEmpty { pieces.append(singles) }
            singles = ""
        }
        for range in words(in: text) {
            if range.lowerBound > end {
                close()
                pieces.append(String(text[end..<range.lowerBound]))
            }
            let word = String(text[range])
            if word.count == 1, isHan(word) {
                singles += word
                if singles.count == longestWord { close() }
            } else {
                close()
                pieces.append(word)
            }
            end = range.upperBound
        }
        close()
        if end < text.endIndex { pieces.append(String(text[end...])) }
        return pieces
    }
}
