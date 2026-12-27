import Foundation

extension AICommand {
    static func asBlock(_ lines: [String]) -> [String] {
        guard let start = lines.firstIndex(where: { !AnswerLines.isBlank($0) }),
            let fence = QuestionChat.Drafts.fence(lines[start]), fence.info != QuestionChat.Drafts.tag,
            let inside = lines[(start + 1)...].first(where: { !AnswerLines.isBlank($0) }),
            AnswerLines.labelValue(inside) != nil
        else { return lines }
        var lines = lines
        lines[start] = String(repeating: "`", count: fence.length) + QuestionChat.Drafts.tag
        return lines
    }

    static func withoutUnsettledLine(_ lines: [String]) -> [String] {
        guard let last = lines.last, !AnswerLines.isBlank(last), AnswerLines.labelValue(last) == nil,
            let separator = lines.firstIndex(where: isDraftsSeparator), separator < lines.count - 1,
            lines[separator..<(lines.count - 1)].allSatisfy({ AnswerLines.isBlank($0) || isDraftsSeparator($0) }),
            openingWords(Array(lines.dropLast()), complete: true) > 0
        else { return lines }
        return Array(lines.dropLast())
    }

    static func openingWords(_ lines: [String], complete: Bool) -> Int {
        guard let label = lines.firstIndex(where: { AnswerLines.labelValue($0) != nil }) else { return 0 }
        let before = lines[..<label], words = QuestionChat.Drafts.trimmed(before)
        guard !words.isEmpty, !before.contains(where: { AnswerLines.isSeparator($0) || QuestionChat.Drafts.fence($0) != nil }),
            words.hasSuffix(":") || words.hasSuffix("：") || labelledVersions(lines[label...]) > 1,
            partsAreLabelled(lines[label...], complete: complete)
        else { return 0 }
        return label
    }

    private static func labelledVersions(_ lines: ArraySlice<String>) -> Int {
        let body = lines.enumerated().map { QuestionChat.Drafts.Line(index: $0.offset, text: $0.element, inCode: false) }
        return QuestionChat.Drafts.versionStarts(body).count
    }

    private static func partsAreLabelled(_ lines: ArraySlice<String>, complete: Bool) -> Bool {
        let later = lines.drop { !isDraftsSeparator($0) }
        let next = later.first { !AnswerLines.isBlank($0) && !isDraftsSeparator($0) }
        return next.map { AnswerLines.labelValue($0) != nil } ?? complete
    }

    private static func isDraftsSeparator(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces) == QuestionChat.Drafts.separator
    }
}
