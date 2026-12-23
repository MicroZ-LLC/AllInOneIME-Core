import Foundation

extension Autocomplete {
    static func unwrapped(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        if text.contains("```") {
            text = text.split(separator: "\n", omittingEmptySubsequences: false).filter { !isFenceLine($0) }.joined(separator: "\n")
        }
        for tag in tags { text = text.replacingOccurrences(of: tag, with: "") }
        return text
    }

    private static func isFenceLine(_ line: Substring) -> Bool {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("```") else { return false }
        return line.drop { $0 == "`" }.allSatisfy { $0.isLetter || $0.isNumber || "-+_".contains($0) }
    }
}
