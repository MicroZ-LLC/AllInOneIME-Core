import Foundation

extension Autocomplete {
    private static let thoughts = #"(?:[\w.-]+:)*(?:\#(AnswerTags.controlNames.sorted().joined(separator: "|")))(?![\w:.-])"#
    private static let thoughtsBegin = try? NSRegularExpression(pattern: #"<\s*"# + thoughts, options: .caseInsensitive)
    private static let thoughtsEnd = try? NSRegularExpression(pattern: #"<\s*/\s*"# + thoughts + #"\s*>"#, options: .caseInsensitive)

    static func afterThoughts(_ raw: String) -> String? {
        guard raw.contains("<") else { return raw }
        let begins = places(of: thoughtsBegin, in: raw), ends = places(of: thoughtsEnd, in: raw)
        let front = begins.first.map { String(raw[..<$0.lowerBound]) }
        guard let end = ends.last?.upperBound else {
            return front.map(isBlank) == true ? nil : holdsAPair(raw) ? raw : front ?? raw
        }
        let rest = String(raw[end...])
        if let last = begins.last?.lowerBound, last >= end || isBlank(rest), !isBlank(String(raw[..<last])) {
            return afterThoughts(String(raw[..<last]))
        }
        if !opens(rest), let mark = raw.range(of: opening, options: [.literal, .backwards])?.lowerBound,
            let done = ends.last(where: { $0.upperBound <= mark })?.upperBound,
            !begins.contains(where: { (done..<mark).contains($0.lowerBound) })
        {
            return String(raw[done...])
        }
        return opens(rest) || !opens(front ?? raw) ? afterThoughts(rest) : raw
    }

    static func answer(in raw: String) -> String? {
        let text = unwrapped(raw)
        guard let first = places(of: thoughtsBegin, in: text).first else { return text }
        let front = String(text[..<first.lowerBound])
        if isBlank(front) { return afterThoughts(text) }
        guard let last = places(of: thoughtsEnd, in: text).last, first.upperBound < last.lowerBound,
            isBlank(String(text[last.upperBound...].prefix { $0 != "<" })), !text[last.upperBound...].contains(">")
        else { return text }
        return onlyJoins(String(text[first.upperBound..<last.lowerBound].drop { $0 != ">" }.dropFirst())) ? text : front
    }

    static func holdsAThoughtsTag(_ text: String) -> Bool { thoughtsBegin?.firstMatch(in: text, range: whole(text)) != nil }

    private static func holdsAPair(_ text: String) -> Bool {
        guard let start = text.range(of: opening, options: .literal)?.upperBound else { return false }
        return text[start...].range(of: closing, options: .literal) != nil
    }

    private static func whole(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    private static func places(of tag: NSRegularExpression?, in text: String) -> [Range<String.Index>] {
        (tag?.matches(in: text, range: whole(text)) ?? []).map {
            String.Index(utf16Offset: $0.range.lowerBound, in: text)..<String.Index(utf16Offset: $0.range.upperBound, in: text)
        }
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
}
