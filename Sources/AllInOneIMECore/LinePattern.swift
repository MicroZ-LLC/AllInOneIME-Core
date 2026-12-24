import Foundation

struct LinePattern: Sendable {
    private let expression: NSRegularExpression?

    init(_ pattern: String) { expression = try? NSRegularExpression(pattern: pattern) }

    func isIn(_ text: String) -> Bool { match(in: text) != nil }

    func range(in text: String) -> Range<String.Index>? { match(in: text).flatMap { Range($0.range, in: text) } }

    func match(in text: String) -> NSTextCheckingResult? {
        expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    func blanked(in text: String) -> String {
        expression?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ") ?? text
    }
}
