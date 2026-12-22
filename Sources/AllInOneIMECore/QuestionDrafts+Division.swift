import Foundation

extension QuestionChat.Drafts {
    struct Line {
        var index: Int
        var text: String
        var inCode: Bool

        var label: Bool { !inCode && AnswerLines.labelValue(text) != nil }
        var separates: Bool { !inCode && AnswerLines.isSeparator(text) }
        var filler: Bool { !inCode && (AnswerLines.isBlank(text) || separates) }
    }

    struct Division {
        var versions: [String]
        var lastSeparator: Int
        var finished: Int
    }

    static func division(of body: [Line], limit: Int) -> Division? {
        guard let first = body.first(where: { !$0.filler }) else { return nil }
        guard first.label else { return byMarks(body, limit: limit) }
        return byLabels(body, limit: limit)
    }

    static func versionStarts(_ body: [Line]) -> [Int] {
        body.indices.filter { body[$0].label && ($0 == body.startIndex || !body[$0 - 1].label) }
    }

    private static func byLabels(_ body: [Line], limit: Int) -> Division? {
        let starts = versionStarts(body)
        guard starts.count > 1, starts.count <= limit else { return nil }
        let cuts = starts.dropFirst().map { cut(before: $0, in: body) }
        let ends = cuts + [body.endIndex]
        let versions = zip(starts, ends).map { text(body[$0..<$1]) }
        guard let last = cuts.last else { return nil }
        return Division(versions: versions, lastSeparator: body[last].index, finished: versions.count - 1)
    }

    private static func cut(before start: Int, in body: [Line]) -> Int {
        var index = start, cut = start
        while index > body.startIndex, body[index - 1].filler {
            index -= 1
            if body[index].separates { cut = index }
        }
        return cut
    }

    private static func byMarks(_ body: [Line], limit: Int) -> Division? {
        let parts = body.split(omittingEmptySubsequences: false, whereSeparator: \.separates).map(text)
        let versions = parts.filter { !$0.isEmpty }
        guard versions.count > 1, versions.count <= limit, let last = body.last(where: \.separates) else { return nil }
        let finished = parts.dropLast().filter { !$0.isEmpty }.count
        return Division(versions: versions, lastSeparator: last.index, finished: finished)
    }

    private static func text(_ lines: ArraySlice<Line>) -> String {
        trimmed(lines.map(\.text)[...])
    }
}
