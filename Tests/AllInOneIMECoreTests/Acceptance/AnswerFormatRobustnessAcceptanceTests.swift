import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct AnswerFormatRobustnessAcceptanceTests {
    static let markers = [
        #"^\s*([-*_—–])(\s*\1){2,}\s*$"#, #"^\s*(?:[-•]\s+|\d{1,2}[.)]\s*)?\**\s*label\s*\d*\**\s*[:：]"#, "```", #"\*\*"#,
        #"^\s*(?:text|drafts|json|plaintext|markdown)\s*$"#, #"^\W*(?:EN|ZH|JA|STYLE_[A-Z]+)\**\s*[:：]"#, #"^\W*title\s*\**\s*[:：]"#,
        #"^\s*(?:option|选项)\s*\d"#, #"^\s*\d[.)]\s"#, #"</?continuation>"#,
    ]

    @Test(arguments: AnswerFormat.all)
    func theWellFormedAnswerReadsAsItsValues(_ format: AnswerFormat) {
        var random = DraftsParserPropertyTests.Seeded(state: 1)
        let answer = format.shape.written([], &random)
        #expect(format.read(answer, true).rows.map(\.text) == format.values, "\(answer.debugDescription)")
    }

    @Test(arguments: AnswerFormat.all)
    func everyDeviationIsReadOrShownWholeAndNothingIsLost(_ format: AnswerFormat) {
        let combinations = AnswerDeviation.combinations(of: format.deviations)
        var failures: [String] = []
        for (index, found) in combinations.enumerated() {
            var random = DraftsParserPropertyTests.Seeded(state: UInt64(20_261_222 + index))
            let answer = format.shape.written(found, &random)
            guard let problem = Self.problem(format, found, answer, &random) else { continue }
            let names = found.map(\.rawValue).sorted().joined(separator: "+")
            failures.append("[\(names)] \(problem) for \(answer.debugDescription)")
        }
        print("FORMATS \(format.name) combinations=\(combinations.count) failed=\(failures.count)")
        #expect(failures.isEmpty, "\(format.name): \(failures.count) failed, such as\n\(failures.prefix(4).joined(separator: "\n"))")
    }

    static func problem(_ format: AnswerFormat, _ found: Set<AnswerDeviation>, _ answer: String,
                        _ random: inout DraftsParserPropertyTests.Seeded) -> String? {
        let final = format.read(answer, true), expected = format.expected(found)
        let texts = final.rows.map(\.text)
        guard expected.allows(texts.count) else { return "\(texts.count) choices, not \(expected): \(texts)" }
        if case .readOrRefused = expected, texts.isEmpty {
            return streamingProblem(format.read, answer, final) { Int.random(in: 1...12, using: &random) }
        }
        var shownWhole = false
        if case .whole = expected { shownWhole = true }
        if case let .readOrWhole(count) = expected { shownWhole = texts.count != count }
        if let exactly = format.texts?(found) {
            guard texts == exactly else { return "read as \(texts)" }
        } else if !shownWhole, let marked = texts.first(where: { marker(in: $0, braces: format.braces) }) {
            return "a marker in \(marked.debugDescription)"
        }
        if let lost = lostWord(format, found, texts + [final.aside]) { return "lost \(lost) in \(texts)" }
        for row in final.rows where !shownWhole {
            if let value = format.exact[row.key], row.text != value { return "\(row.key) is \(row.text.debugDescription)" }
        }
        return streamingProblem(format.read, answer, final) { Int.random(in: 1...12, using: &random) }
    }

    static func marker(in text: String, braces: Bool) -> Bool {
        if braces, text.contains(where: { $0 == "{" || $0 == "}" }) { return true }
        return text.split(whereSeparator: \.isNewline).contains { line in
            markers.contains { line.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
        }
    }

    static func lostWord(_ format: AnswerFormat, _ found: Set<AnswerDeviation>, _ shown: [String]) -> String? {
        let multiline = found.contains(.multiline) && !format.shape.secondReplaces
        let written = format.words ?? format.shape.pieces.flatMap { words($0.text) + (multiline ? words($0.second) : []) }
        let all = shown.joined(separator: "\n")
        return written.first { !all.contains($0) }
    }

    static func words(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func streamingProblem(_ read: (String, Bool) -> AnswerReading, _ answer: String, _ final: AnswerReading,
                                 step: () -> Int) -> String? {
        let whole = Dictionary(final.rows.map { ($0.key, $0.text) }) { first, _ in first }
        let scalars = answer.unicodeScalars
        var end = scalars.startIndex, finished: [String: String] = [:]
        while end != scalars.endIndex {
            end = scalars.index(end, offsetBy: step(), limitedBy: scalars.endIndex) ?? scalars.endIndex
            let prefix = String(scalars[..<end])
            let rows = read(prefix, false).rows.filter(\.finished)
            let now = Dictionary(rows.map { ($0.key, $0.text) }) { first, _ in first }
            if let gone = finished.first(where: { now[$0.key] != $0.value }) {
                return "a finished row changed or went: \(gone.value.debugDescription) at \(prefix.debugDescription)"
            }
            if let wrong = now.first(where: { whole[$0.key] != $0.value }) {
                return "row finished as \(wrong.value.debugDescription), at last \((whole[wrong.key] ?? "none").debugDescription)"
            }
            finished = now
        }
        return nil
    }
}
