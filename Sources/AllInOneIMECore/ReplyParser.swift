import Foundation

public enum ReplyParser {
    public static let maxReplies = 3

    private static let tag = try? NSRegularExpression(pattern: #"<\s*(/?)\s*reply\s*>"#, options: .caseInsensitive)
    private static let halfTag = #"<\s*/?\s*(?:r(?:e(?:p(?:l(?:y\s*)?)?)?)?)?$"#

    public static func parse(_ text: String, isFinal: Bool, request: [String] = [], hasContext: Bool = false) -> [CandidateLine] {
        Array(marks(in: text, isFinal: isFinal, request: request, hasContext: hasContext).filter { !$0.text.isEmpty }.prefix(maxReplies))
    }

    static func isWellFormed(_ text: String, request: [String], hasContext: Bool = false) -> Bool {
        let all = marks(in: text, isFinal: true, request: request, hasContext: hasContext)
        return all.count == maxReplies && all.allSatisfy { !$0.text.isEmpty }
    }

    static func marked(_ replies: [String]) -> String {
        replies.map { "<reply>\($0)</reply>" }.joined(separator: "\n")
    }

    private static func marks(in text: String, isFinal: Bool, request: [String], hasContext: Bool) -> [CandidateLine] {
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
        func isBlank(_ from: Int, _ to: Int) -> Bool {
            let between = ns.substring(with: NSRange(location: from, length: to - from))
            return AnswerTags.isEmptyControl(between, request: request)
        }
        func blockRange(_ open: NSTextCheckingResult) -> NSRange {
            let after = ns.substring(from: NSMaxRange(open.range))
            let name = ns.substring(with: open.range(at: 1))
            let ends = isFinal && start != nil ? replyEnds(in: after) : (own: nil, first: nil)
            let first = AnswerTags.closing(name, in: after, final: isFinal).map { NSMaxRange(NSRange($0, in: after)) }
            let balanced =
                ends.own == nil ? first : AnswerTags.closing(name, in: after, final: false).map { NSMaxRange(NSRange($0, in: after)) }
            let length = balanced ?? [first, ends.own].compactMap { $0 }.min() ?? ends.first ?? (after as NSString).length
            return NSRange(location: open.range.location, length: open.range.length + length)
        }
        let controls = controlTags(in: text, request: request)
        var end = 0
        for match in tag.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            while end < match.range.location,
                let block = controls.first(where: { $0.range.location >= end }).map(blockRange),
                block.location < match.range.location, start == nil || isBlank(end, block.location)
            {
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
        return out.map { withoutOpeningBlocks($0, request: request) }.map { line in
            let isControl = AnswerTags.isControl(
                AnswerTags.read(line.text, final: line.isComplete), request: request, final: line.isComplete)
            let asksForContext = !hasContext && namesContext(line.text, request: request)
            return isControl || holdsATag(line.text) || asksForContext ? CandidateLine("", isComplete: line.isComplete) : line
        }
    }

    private static func withoutOpeningBlocks(_ line: CandidateLine, request: [String]) -> CandidateLine {
        var rest = line.text
        while let open = controlTags(in: rest, request: request).first {
            let ns = rest as NSString
            guard AnswerTags.isEmptyControl(ns.substring(to: open.range.location), request: request) else { break }
            let after = ns.substring(from: NSMaxRange(open.range))
            guard let end = AnswerTags.closing(ns.substring(with: open.range(at: 1)), in: after, final: line.isComplete) else { break }
            rest = after[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let asked = request.joined(separator: "\n").lowercased()
        while let tag = emptyControlTag?.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
            let ns = rest as NSString
            guard !AnswerTags.names(ns.substring(with: tag.range(at: 1)).lowercased(), in: asked) else { break }
            rest = ns.substring(from: NSMaxRange(tag.range))
        }
        return rest.isEmpty ? line : CandidateLine(rest, isComplete: line.isComplete)
    }

    private static func holdsATag(_ text: String) -> Bool {
        tag?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func namesContext(_ text: String, request: [String]) -> Bool {
        let asked = request.joined(separator: "\n").lowercased(), ns = text as NSString
        return contextTag?.matches(in: text, range: NSRange(location: 0, length: ns.length)).contains {
            !AnswerTags.names(ns.substring(with: $0.range(at: 1)).lowercased(), in: asked)
        } ?? false
    }

    private static func replyEnds(in text: String) -> (own: Int?, first: Int?) {
        var depth = 1, first: Int?
        for match in tag?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            let closes = match.range(at: 1).length > 0
            depth += closes ? -1 : 1
            if closes { first = first ?? match.range.location }
            if depth == 0 { return (match.range.location, first) }
        }
        return (nil, first)
    }

    private static let controlName = #"<\s*((?:[\w.-]+:)*(?:\#(AnswerTags.controlNames.sorted().joined(separator: "|"))))(?![\w:.-])"#
    private static let controlTag = try? NSRegularExpression(pattern: controlName + "[^>]*(?<!/)>", options: .caseInsensitive)
    private static let emptyControlTag = try? NSRegularExpression(
        pattern: #"^\s*"# + controlName + #"[^<>]*/>\s*"#, options: .caseInsensitive)

    private static let contextTag = try? NSRegularExpression(
        pattern: #"</?(\#(AnswerTags.contextNames.sorted().joined(separator: "|")))(?![\w:.-])[^<>]*(?:>|$)"#, options: .caseInsensitive)

    private static func controlTags(in text: String, request: [String]) -> [NSTextCheckingResult] {
        let asked = request.joined(separator: "\n").lowercased(), ns = text as NSString
        return controlTag?.matches(in: text, range: NSRange(location: 0, length: ns.length)).filter {
            !AnswerTags.names(ns.substring(with: $0.range(at: 1)).lowercased(), in: asked)
        } ?? []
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
