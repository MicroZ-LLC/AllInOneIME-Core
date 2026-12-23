import Foundation

extension Autocomplete {
    private static let thoughts = #"(?:[\w.-]+:)*(?:\#(AnswerTags.controlNames.sorted().joined(separator: "|")))(?![\w:.-])"#
    private static let thoughtsBegin = try? NSRegularExpression(pattern: #"<\s*"# + thoughts, options: .caseInsensitive)
    private static let thoughtsEnd = try? NSRegularExpression(pattern: #"<\s*/\s*"# + thoughts + #"\s*>"#, options: .caseInsensitive)

    static func afterThoughts(_ raw: String) -> String? {
        guard raw.contains("<") else { return raw }
        let first = place(of: thoughtsBegin?.firstMatch(in: raw, range: whole(raw)), in: raw)?.lowerBound
        let front = first.map { String(raw[..<$0]) }, begins = front.map(isBlank) ?? false
        guard let end = place(of: thoughtsEnd?.matches(in: raw, range: whole(raw)).last, in: raw)?.upperBound else {
            return begins ? nil : front ?? raw
        }
        let rest = String(raw[end...])
        if let front, !begins, isBlank(rest) { return front }
        if begins, isBlank(rest), let last = place(of: thoughtsBegin?.matches(in: raw, range: whole(raw)).last, in: raw)?.lowerBound,
           !isBlank(String(raw[..<last])) { return afterThoughts(String(raw[..<last])) }
        return opens(rest) || !opens(front ?? raw) ? afterThoughts(rest) : raw
    }

    static func answer(in raw: String) -> String? {
        let text = unwrapped(raw)
        guard let first = place(of: thoughtsBegin?.firstMatch(in: text, range: whole(text)), in: text) else { return text }
        let front = String(text[..<first.lowerBound])
        if isBlank(front) { return afterThoughts(text) }
        guard let last = place(of: thoughtsEnd?.matches(in: text, range: whole(text)).last, in: text), first.upperBound < last.lowerBound,
              isBlank(String(text[last.upperBound...])) else { return text }
        let thought = text[first.upperBound..<last.lowerBound].drop { $0 != ">" }.dropFirst().trimmingCharacters(in: .whitespaces)
        return joiningWords.contains(thought.lowercased()) ? text : front
    }

    private static func whole(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    private static func place(of match: NSTextCheckingResult?, in text: String) -> Range<String.Index>? {
        guard let range = match?.range else { return nil }
        return String.Index(utf16Offset: range.lowerBound, in: text)..<String.Index(utf16Offset: range.upperBound, in: text)
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
}
