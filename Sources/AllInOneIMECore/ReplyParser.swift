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
        func close(at end: Int, isComplete: Bool = true) {
            guard let from = start else { return }
            let inside = ns.substring(with: NSRange(location: from, length: end - from))
            out.append(CandidateLine(written(isComplete ? inside : withoutHalfTag(inside)), isComplete: isComplete))
            start = nil
        }
        for match in tag.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            close(at: match.range.location)
            if match.range(at: 1).length == 0 { start = NSMaxRange(match.range) }
        }
        if isFinal, let from = start {
            let isFenced = text[..<(text.firstIndex(of: "<") ?? text.startIndex)].contains("```")
            let last = withoutHalfTag(isFenced ? withoutClosingFence(ns.substring(from: from)) : ns.substring(from: from))
            out.append(CandidateLine(written(last), isComplete: true))
        } else {
            close(at: ns.length, isComplete: false)
        }
        return out.map { line in
            let isControl = AnswerTags.isControl(AnswerTags.read(line.text), request: request, final: line.isComplete)
            return isControl ? CandidateLine("", isComplete: line.isComplete) : line
        }
    }

    private static func withoutHalfTag(_ text: String) -> String {
        text.replacingOccurrences(of: halfTag, with: "", options: [.regularExpression, .caseInsensitive])
    }

    private static func withoutClosingFence(_ text: String) -> String {
        text.replacingOccurrences(of: #"\r?\n\s*```\s*$"#, with: "", options: .regularExpression)
    }

    private static func written(_ text: String) -> String {
        Converter.cleaned(text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
