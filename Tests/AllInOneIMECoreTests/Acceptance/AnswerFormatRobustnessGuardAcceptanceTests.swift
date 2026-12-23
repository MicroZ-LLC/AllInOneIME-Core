import Foundation
import Testing
@testable import AllInOneIMECore

enum PromptScanner {
    private static let type = #"^(?:(?:public|package|private|internal|fileprivate|final|indirect)\s+)*"#
        + #"(?:enum|struct|class|extension|actor)\s+([\w.]+)"#
    private static let modifiers = #"^\s*(?:(?:public|package|private|internal|fileprivate|override|nonisolated|mutating)\s+)*"#
    private static let function = modifiers + #"(?:static\s+)?func\s+(\w+)"#
    private static let declaration = modifiers + #"(?:static\s+let|(?:static\s+)?func)\s+(system|\w*(?:System|Rule))\b"#

    static func prompts(in source: String) -> Set<String> {
        let lines = source.components(separatedBy: "\n")
        var found = Set<String>(), typeName = "", functionName = ""
        for (index, line) in lines.enumerated() {
            if let name = captured(type, line) { typeName = name }
            if let name = captured(function, line) { functionName = name }
            if line.contains("ConverseRequest(") { found.insert(typeName + "." + functionName) }
            if let name = captured(declaration, line), holdsText(lines, from: index) { found.insert(typeName + "." + name) }
        }
        return found
    }

    private static func holdsText(_ lines: [String], from start: Int) -> Bool {
        func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }
        let own = indent(lines[start])
        let rest = lines.dropFirst(start + 1).prefix { $0.isEmpty || indent($0) > own }
        return ([lines[start]] + rest).contains { $0.contains("\"") }
    }

    private static func captured(_ pattern: String, _ line: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[range])
    }
}

@Suite struct AnswerFormatRobustnessGuardAcceptanceTests {
    static let askingNoFormat: Set<String> = [
        "Prompt.screenshotRule", "Prompt.replyScreenshotRule", "Prompt.liveDataRule", "Prompt.frontContextRule", "QuestionChat.fitting",
    ]

    static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: sources.path)))
    func everyPromptInTheSourcesHasARowInTheTable() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
        var found = Set<String>()
        for case let file as URL in files where file.pathExtension == "swift" {
            found.formUnion(PromptScanner.prompts(in: try String(contentsOf: file, encoding: .utf8)))
        }
        let covered = Set(AnswerFormat.all.flatMap(\.prompts)).union(Self.askingNoFormat)
        #expect(found.subtracting(covered).isEmpty,
                "add a row to the table in AnswerFormatRobustnessTable.swift for \(found.subtracting(covered).sorted())")
        #expect(covered.subtracting(found).isEmpty, "no longer in Sources: \(covered.subtracting(found).sorted())")
    }

    @Test func theScannerFindsANewPrompt() {
        let source = """
            extension Prompt {
                static let summarySystem = \"\"\"
                    Reply with a summary.
                    \"\"\"
                static func toneRule(_ tone: String) -> String {
                    "Sound " + tone
                }
                static var system: Stores? { nil }
                static func summaryRequest(_ text: String) -> ConverseRequest {
                    ConverseRequest(system: [.init(summarySystem)], messages: [])
                }
            }
            """
        #expect(PromptScanner.prompts(in: source) == ["Prompt.summarySystem", "Prompt.toneRule", "Prompt.summaryRequest"])
    }
}
