import Testing
@testable import AllInOneIMECore

@Suite struct AnswerFormatRobustnessStreamingAcceptanceTests {
    static let labelForms = [
        "label: B", "label：B", "label : B", "**label:** B", "**label**: B", "**label: B**", "1. label: B", "1) label: B",
        "- label: B", "label 1: B",
    ]

    static func problem(_ read: (String, Bool) -> AnswerReading, _ answer: String) -> String? {
        AnswerFormatRobustnessAcceptanceTests.streamingProblem(read, answer, read(answer, true)) { 1 }
    }

    @Test(arguments: AnswerFormat.all)
    func streamedCharacterByCharacterAFinishedRowNeverChanges(_ format: AnswerFormat) {
        let singles: [Set<AnswerDeviation>] = [[]] + format.deviations.map { [$0] }
        var failures: [String] = []
        for (index, found) in singles.enumerated() {
            var random = DraftsParserPropertyTests.Seeded(state: UInt64(20_261_222 + index))
            let answer = format.shape.written(found, &random)
            guard let problem = Self.problem(format.read, answer) else { continue }
            failures.append("[\(found.map(\.rawValue).joined())] \(problem) for \(answer.debugDescription)")
        }
        print("STREAMED \(format.name) answers=\(singles.count) failed=\(failures.count)")
        #expect(failures.isEmpty, "\(format.name): \(failures.prefix(4).joined(separator: "\n"))")
    }

    @Test(arguments: labelForms)
    func wordsBeforeLabelsOfAnyFormFinishNoRowThatLaterChanges(_ form: String) {
        let first = form.replacingOccurrences(of: "B", with: "A")
        for opening in ["label: A", first] {
            let answer = "Here are two versions:\n\(opening)\nOne.\n---\n\(form)\nTwo."
            let final = AnswerReaders.aiVersions(answer, final: true)
            #expect(final.rows.map(\.text) == ["One.", "Two."], "\(answer.debugDescription)")
            let found = Self.problem(AnswerReaders.aiVersions, answer)
            #expect(found == nil, "\(answer.debugDescription): \(found ?? "")")
        }
    }
}
