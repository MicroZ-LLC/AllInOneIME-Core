import Foundation

public enum ReplyParser {
    public static let maxReplies = 3

    private static let tag = try? NSRegularExpression(pattern: #"<\s*(/?)\s*reply\s*>"#, options: .caseInsensitive)
    private static let halfTag = #"<\s*/?\s*(?:r(?:e(?:p(?:l(?:y\s*)?)?)?)?)?$"#

    public static func parse(_ text: String, isFinal: Bool, request: [String] = []) -> [CandidateLine] {
        Array(marks(in: text, isFinal: isFinal, request: request).filter { !$0.text.isEmpty }.prefix(maxReplies))
    }

    static func isWellFormed(_ text: String, request: [String]) -> Bool {
        let all = marks(in: text, isFinal: true, request: request)
        return all.count == maxReplies && all.allSatisfy { !$0.text.isEmpty }
    }

    static func marked(_ replies: [String]) -> String {
        replies.map { "<reply>\($0)</reply>" }.joined(separator: "\n")
    }

    private static func marks(in text: String, isFinal: Bool, request: [String]) -> [CandidateLine] {
        guard let tag else { return [] }
        let ns = text as NSString
        var out: [CandidateLine] = [], start: Int?
        let isFenced = text[..<(text.firstIndex(of: "<") ?? text.startIndex)].contains("```")
        func unfenced(_ text: String) -> String { isFenced ? withoutClosingFence(text) : text }
        func close(at end: Int, isComplete: Bool = true) {
            guard let from = start else { return }
            let inside = ns.substring(with: NSRange(location: from, length: end - from))
            out.append(CandidateLine(written(isComplete ? inside : withoutHalfTag(unfenced(inside))), isComplete: isComplete))
            start = nil
        }
        let control = controlBlock(in: text, request: request)
        var end = 0
        for match in tag.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            while start == nil, end < match.range.location,
                  let block = control?.firstMatch(in: text, range: NSRange(location: end, length: ns.length - end))?.range,
                  block.location < match.range.location {
                end = NSMaxRange(block)
            }
            guard match.range.location >= end else { continue }
            close(at: match.range.location)
            end = NSMaxRange(match.range)
            if match.range(at: 1).length == 0 { start = NSMaxRange(match.range) }
        }
        if isFinal, let from = start {
            let last = withoutHalfTag(unfenced(ns.substring(from: from)))
            out.append(CandidateLine(written(last), isComplete: true))
        } else {
            close(at: ns.length, isComplete: false)
        }
        return out.map { line in
            let isControl = AnswerTags.isControl(AnswerTags.read(line.text), request: request, final: line.isComplete)
            return isControl ? CandidateLine("", isComplete: line.isComplete) : line
        }
    }

    private static func controlBlock(in text: String, request: [String]) -> NSRegularExpression? {
        let asked = request.joined(separator: "\n").lowercased()
        let names = AnswerTags.controlNames.filter { !asked.contains("<" + $0) }.sorted().joined(separator: "|")
        let pattern = #"<\s*(\#(names))(?![\w-])[^>]*(?<!/)>.*?(?:<\s*/\s*\1\s*>|$)"#
        guard !names.isEmpty, AnswerTags.controlNames.contains(where: { text.range(of: $0, options: .caseInsensitive) != nil }) else { return nil }
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    private static func withoutHalfTag(_ text: String) -> String {
        text.replacingOccurrences(of: halfTag, with: "", options: [.regularExpression, .caseInsensitive])
    }

    private static func withoutClosingFence(_ text: String) -> String {
        text.replacingOccurrences(of: #"\r?\n\s*`{1,3}\s*$"#, with: "", options: .regularExpression)
    }

    private static func written(_ text: String) -> String {
        Converter.cleaned(text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
