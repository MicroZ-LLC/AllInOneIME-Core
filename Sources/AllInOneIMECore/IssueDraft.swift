import Foundation

public enum IssueDraft {
    public static let maxTitleLength = 80
    public static let timeout: TimeInterval = 20

    public struct Context: Equatable, Sendable {
        public var trace: [String]
        public var frontApp: String?
        public var problems: [String]

        public init(trace: [String] = [], frontApp: String? = nil, problems: [String] = []) {
            self.trace = trace
            self.frontApp = frontApp
            self.problems = problems
        }

        public var facts: [String] {
            ["Front app: " + (frontApp.flatMap { $0.isEmpty ? nil : $0 } ?? "-")] + problems
        }
    }

    public static func template(sentence: String, context: Context, diagnostics: IssueReport.Diagnostics) -> IssueReport {
        IssueReport(title: sentence, sentence: sentence, diagnostics: diagnostics, facts: context.facts, trace: context.trace)
    }

    public static func written(_ answer: String, onto report: IssueReport) -> IssueReport? {
        let parsed = parse(answer)
        guard !parsed.body.isEmpty else { return nil }
        var written = report
        written.title = String(IssueReport.oneLine(parsed.title.isEmpty ? report.title : parsed.title).prefix(maxTitleLength))
        written.written = parsed.body
        return written
    }

    public static func parse(_ answer: String) -> (title: String, body: String) {
        var lines = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        guard let first = lines.first else { return ("", "") }
        let marks = CharacterSet(charactersIn: "#*_` \t\"")
        let plain = first.trimmingCharacters(in: marks)
        var title = ""
        if plain.lowercased().hasPrefix("title:") {
            title = String(plain.dropFirst("title:".count)).trimmingCharacters(in: marks)
            lines.removeFirst()
        } else if !first.hasPrefix("#") {
            title = plain
            lines.removeFirst()
        }
        let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (title, body)
    }

    public static func isEnglish(_ sentence: String) -> Bool {
        sentence.unicodeScalars.allSatisfy { !CharacterSet.letters.contains($0) || $0.isASCII }
    }

    public static let system = """
        You write a bug report for AllInOneIME, a macOS input method, from what its user wrote (one sentence in any \
        language, or nothing) and the facts the input method collected. Reply in English, in exactly this form and \
        nothing else:
        Title: <what went wrong, one line, at most 80 characters>

        ### What happened

        <one or two sentences>

        ### Steps to reproduce

        1. <a step>

        ### What you expected

        <one sentence>

        Write the steps from the event trace: it lists, oldest first, how many seconds before the report each event \
        was, and only kinds of events (a key's class such as "letter", never which letter; a candidate's place; a \
        command's kind), never the text. Name the app by its bundle id only when it matters. Don't invent what the \
        facts don't say: where something isn't known, say so briefly. No other sections, no preamble, no closing remarks.
        """

    public static func prompt(for report: IssueReport) -> String {
        var parts = ["The user's words: " + (report.sentence.isEmpty ? "(none)" : report.sentence)]
        parts.append("Facts:\n" + report.facts.map { "- " + $0 }.joined(separator: "\n"))
        parts.append("Event trace (oldest first, seconds before the report):\n"
                     + (report.trace.isEmpty ? "- (nothing recorded)" : report.trace.map { "- " + $0 }.joined(separator: "\n")))
        parts.append("Diagnostics:\n" + report.lines.map { "- " + $0 }.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    public static func preview(_ answer: String, lines limit: Int = 3) -> (title: String, lines: [String]) {
        let parsed = parse(answer)
        return (IssueReport.oneLine(parsed.title), firstLines(of: parsed.body, limit: limit))
    }

    public static func firstLines(of body: String, limit: Int = 3) -> [String] {
        let lines = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces)) }
            .filter { !$0.isEmpty && !$0.hasPrefix("<!--") }
        return Array(lines.prefix(limit))
    }
}
