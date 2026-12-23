import Foundation

extension Autocomplete {
    private static let thoughts = #"(?:[\w.-]+:)*(?:\#(AnswerTags.controlNames.sorted().joined(separator: "|")))(?![\w:.-])"#
    private static let thoughtsBegin = try? NSRegularExpression(pattern: #"<\s*"# + thoughts, options: .caseInsensitive)
    private static let thoughtsEnd = try? NSRegularExpression(pattern: #"<\s*/\s*"# + thoughts + #"\s*>"#, options: .caseInsensitive)

    static func afterThoughts(_ raw: String) -> String? {
        guard raw.contains("<") else { return raw }
        let begins = thoughtsBegin?.matches(in: raw, range: whole(raw)) ?? []
        let front = place(of: begins.first, in: raw).map { String(raw[..<$0.lowerBound]) }
        guard let end = place(of: thoughtsEnd?.matches(in: raw, range: whole(raw)).last, in: raw)?.upperBound else {
            return front.map(isBlank) == true ? nil : holdsAPair(raw) ? raw : front ?? raw
        }
        let rest = String(raw[end...])
        if let last = place(of: begins.last, in: raw)?.lowerBound, last >= end || isBlank(rest), !isBlank(String(raw[..<last])) {
            return afterThoughts(String(raw[..<last]))
        }
        return opens(rest) || !opens(front ?? raw) ? afterThoughts(rest) : raw
    }

    static func answer(in raw: String) -> String? {
        let text = unwrapped(raw)
        guard let first = place(of: thoughtsBegin?.firstMatch(in: text, range: whole(text)), in: text) else { return text }
        let front = String(text[..<first.lowerBound])
        if isBlank(front) { return afterThoughts(text) }
        guard let last = place(of: thoughtsEnd?.matches(in: text, range: whole(text)).last, in: text), first.upperBound < last.lowerBound,
              isBlank(String(text[last.upperBound...].prefix { $0 != "<" })), !text[last.upperBound...].contains(">") else { return text }
        return onlyJoins(String(text[first.upperBound..<last.lowerBound].drop { $0 != ">" }.dropFirst())) ? text : front
    }

    static func holdsAThoughtsTag(_ text: String) -> Bool { thoughtsBegin?.firstMatch(in: text, range: whole(text)) != nil }

    private static func holdsAPair(_ text: String) -> Bool {
        guard let start = text.range(of: opening, options: .literal)?.upperBound else { return false }
        return text[start...].range(of: closing, options: .literal) != nil
    }

    private static func whole(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    private static func place(of match: NSTextCheckingResult?, in text: String) -> Range<String.Index>? {
        guard let range = match?.range else { return nil }
        return String.Index(utf16Offset: range.lowerBound, in: text)..<String.Index(utf16Offset: range.upperBound, in: text)
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
}
