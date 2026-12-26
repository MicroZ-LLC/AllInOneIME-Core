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
        guard !report.sentence.isEmpty else { return undescribed(stepsIn: parsed.body, onto: report) }
        var written = report
        written.title = String(IssueReport.oneLine(parsed.title.isEmpty ? report.title : parsed.title).prefix(maxTitleLength))
        written.written = parsed.body
        return written
    }

    private static let stepsHeading = "### Steps to reproduce"

    private static func undescribed(stepsIn body: String, onto report: IssueReport) -> IssueReport? {
        guard let heading = body.range(of: stepsHeading) else { return nil }
        let steps = body[heading.upperBound...].split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix { $0.range(of: "^[0-9]+[.)] ", options: .regularExpression) != nil }
            .joined(separator: "\n")
        guard !steps.isEmpty else { return nil }
        var written = report
        written.written = "### What happened\n\nThe reporter didn't say what went wrong.\n\n### The last steps before the report\n\n" + steps
        return written
    }

    public static func parse(_ answer: String) -> (title: String, body: String) {
        var lines = answer.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let fenced = removingOpening(&lines)
        var title = ""
        if let first = lines.first {
            if let written = titled(first) {
                lines.removeFirst()
                title = written.isEmpty ? takingTitle(&lines) : written
            } else if !first.hasPrefix("#") {
                title = first.trimmingCharacters(in: marks)
                lines.removeFirst()
            }
        }
        if fenced { removeClosing(&lines) }
        return (title, lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static let marks = CharacterSet(charactersIn: "#*_` \t\"")

    private static func titled(_ line: String) -> String? {
        let plain = line.trimmingCharacters(in: marks)
        guard plain.lowercased().hasPrefix("title") else { return nil }
        let rest = plain.dropFirst("title".count).drop { $0 == " " || $0 == "*" }
        guard let colon = rest.first, colon == ":" || colon == "：" else { return nil }
        return String(rest.dropFirst()).trimmingCharacters(in: marks)
    }

    private static func removingOpening(_ lines: inout [String]) -> Bool {
        dropBlank(&lines)
        var lead = 0, fenced = false, words = 0
        for (index, line) in lines.enumerated() {
            if titled(line) != nil {
                lead = index
                break
            }
            if isFence(line) {
                fenced = true
            } else if !AnswerLines.isBlank(line) {
                words += 1
                if words > 1 || line.hasPrefix("#") { break }
            }
        }
        if lead == 0, let first = lines.first, isFence(first) { (lead, fenced) = (1, true) }
        fenced = fenced && lines.prefix(lead).contains(where: isFence)
        lines.removeFirst(lead)
        dropBlank(&lines)
        return fenced
    }

    private static func takingTitle(_ lines: inout [String]) -> String {
        dropBlank(&lines)
        guard let next = lines.first, !next.hasPrefix("#") else { return "" }
        lines.removeFirst()
        return next.trimmingCharacters(in: marks)
    }

    private static func dropBlank(_ lines: inout [String]) {
        lines.removeFirst(lines.prefix(while: AnswerLines.isBlank).count)
    }

    private static func isFence(_ line: String) -> Bool {
        QuestionChat.Drafts.fence(line) != nil
    }

    private static func removeClosing(_ lines: inout [String]) {
        guard lines.filter(isFence).count % 2 == 1,
              let closing = lines.lastIndex(where: { QuestionChat.Drafts.fence($0)?.info.isEmpty == true }) else { return }
        lines.remove(at: closing)
    }

    public static func isEnglish(_ sentence: String) -> Bool {
        sentence.unicodeScalars.allSatisfy { !CharacterSet.letters.contains($0) || $0.isASCII }
    }

    public static let system = """
        You write a bug report for AllInOneIME, an input method, from what its user wrote (one sentence in any \
        language, or nothing) and the facts the input method collected. Reply in English, in exactly this form and \
        nothing else:
        Title: <what went wrong, one line, at most 80 characters>

        ### What happened

        <one or two sentences>

        \(stepsHeading)

        1. <a step>

        ### What you expected

        <one sentence>

        Write the steps from the event trace: it lists, oldest first, how many seconds before the report each event \
        was, and only kinds of events (a key's class such as "letter", never which letter; a candidate's place; a \
        command's kind), never the text. Name the app by its bundle id only when it matters. Don't invent what the \
        facts don't say: where something isn't known, say so briefly. When the user wrote nothing, nobody said that \
        anything went wrong: don't name a problem, only list the last steps. No other sections, no preamble, no closing remarks.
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

    public static func preview(_ answer: String, onto report: IssueReport) -> (title: String, lines: [String]) {
        guard report.sentence.isEmpty else { return preview(answer) }
        return ("", written(answer, onto: report)?.written.map { firstLines(of: $0) } ?? [])
    }

    public static func firstLines(of body: String, limit: Int = 3) -> [String] {
        let lines = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces)) }
            .filter { !$0.isEmpty && !$0.hasPrefix("<!--") }
        return Array(lines.prefix(limit))
    }
}
