import Foundation

extension Autocomplete {
    private static let thoughts = #"(?:[\w.-]+:)*(?:\#(AnswerTags.controlNames.sorted().joined(separator: "|")))(?![\w:.-])"#
    private static let thoughtsBegin = try? NSRegularExpression(pattern: #"^\s*<\s*"# + thoughts, options: .caseInsensitive)
    private static let thoughtsEnd = try? NSRegularExpression(pattern: #"<\s*/\s*"# + thoughts + #"\s*>"#, options: .caseInsensitive)

    static func afterThoughts(_ raw: String) -> String? {
        guard raw.contains("<") else { return raw }
        let begins = beginsWithThoughts(raw)
        guard let last = thoughtsEnd?.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).last,
              let end = Range(last.range, in: raw)?.upperBound else { return begins ? nil : raw }
        let rest = String(raw[end...])
        guard begins || opens(rest) || !opens(raw) else { return raw }
        return beginsWithThoughts(rest) ? nil : rest
    }

    private static func beginsWithThoughts(_ text: String) -> Bool {
        thoughtsBegin?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
