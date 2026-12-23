import Foundation

extension Autocomplete {
    private static let thoughts = #"(?:[\w.-]+:)*(?:\#(AnswerTags.controlNames.sorted().joined(separator: "|")))(?![\w:.-])"#
    private static let thoughtsBegin = try? NSRegularExpression(pattern: #"<\s*"# + thoughts, options: .caseInsensitive)
    private static let thoughtsEnd = try? NSRegularExpression(pattern: #"<\s*/\s*"# + thoughts + #"\s*>"#, options: .caseInsensitive)

    static func afterThoughts(_ raw: String) -> String? {
        guard raw.contains("<") else { return raw }
        let first = place(of: thoughtsBegin?.firstMatch(in: raw, range: whole(raw)), in: raw)?.lowerBound
        let begins = first.map { isBlank(raw[..<$0]) } ?? false
        guard let end = place(of: thoughtsEnd?.matches(in: raw, range: whole(raw)).last, in: raw)?.upperBound else { return begins ? nil : raw }
        let rest = String(raw[end...])
        if let first, !begins, isBlank(raw[end...]) { return String(raw[..<first]) }
        return begins || opens(rest) || !opens(raw) ? afterThoughts(rest) : raw
    }

    private static func whole(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    private static func place(of match: NSTextCheckingResult?, in text: String) -> Range<String.Index>? {
        match.flatMap { Range($0.range, in: text) }
    }

    private static func isBlank(_ text: Substring) -> Bool { text.allSatisfy(\.isWhitespace) }
}
