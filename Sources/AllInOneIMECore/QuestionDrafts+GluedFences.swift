import Foundation

extension QuestionChat.Drafts {
    static func withFencesOnTheirOwnLines(_ lines: [String]) -> [String] {
        guard lines.contains(where: { $0.contains("```") }) else { return lines }
        var scanner = Scanner(), out: [String] = []
        for (index, line) in lines.enumerated() {
            let pieces = split(line, in: scanner.place, isLast: index == lines.count - 1) ?? [line]
            for piece in pieces { _ = scanner.read(piece) }
            out += pieces
        }
        return out
    }

    private static func split(_ line: String, in place: Scanner.Place, isLast: Bool) -> [String]? {
        guard let ticks = line.range(of: "```"), !line[..<ticks.lowerBound].allSatisfy(\.isWhitespace) else { return nil }
        let after = line[ticks.upperBound...].trimmingCharacters(in: .whitespaces).lowercased(), separates: Bool
        switch place {
        case .answer: separates = after == tag || isLast && !after.isEmpty && tag.hasPrefix(after)
        case .block(3): separates = after.isEmpty
        case .block, .code, .nested: separates = false
        }
        return separates ? [String(line[..<ticks.lowerBound]), String(line[ticks.lowerBound...])] : nil
    }
}
