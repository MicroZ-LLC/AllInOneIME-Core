import Foundation
@testable import AllInOneIMECore

enum AIDrafts {
    static func block(_ versions: [String], labels: [String] = []) -> String {
        let parts = versions.enumerated().map { index, text in
            labels.indices.contains(index) ? "label: \(labels[index])\n\(text)" : text
        }
        return "```drafts\n" + parts.joined(separator: "\n---\n") + "\n```"
    }

    static func answer(_ result: ConversionResult) -> String {
        result.versions.map(\.text).joined(separator: "\n")
    }

    static func versions(_ result: ConversionResult, complete: Bool = true) -> [String] {
        AICommand.round(question: "", written: answer(result), complete: complete).versions.map { AICommand.labelled($0).text }
    }

    static func labels(_ result: ConversionResult) -> [String] {
        AICommand.round(question: "", written: answer(result), complete: true).versions.map { AICommand.labelled($0).label }
    }
}
