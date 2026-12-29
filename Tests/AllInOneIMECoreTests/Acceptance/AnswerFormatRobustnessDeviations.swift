@testable import AllInOneIMECore

enum AnswerDeviation: String, CaseIterable, Sendable {
    case separatorMissing, otherSeparator, spacesAround, extraBlankLines, crlf, fullWidthColon, markedLabel
    case fencedAll, fenceMissing, fenceUnclosed, sentenceBefore, sentenceAfter, tagAlone, multiline
    case tagCapitals, lastTagMissing

    static func combinations(of deviations: [AnswerDeviation]) -> [Set<AnswerDeviation>] {
        var out: [Set<AnswerDeviation>] = [[]]
        for (index, first) in deviations.enumerated() {
            out.append([first])
            for second in deviations.dropFirst(index + 1) where !contradict(first, second) { out.append([first, second]) }
        }
        return out
    }

    private static func contradict(_ first: AnswerDeviation, _ second: AnswerDeviation) -> Bool {
        let pair: Set = [first, second]
        return pair == [.fenceMissing, .fenceUnclosed] || pair == [.fenceMissing, .fencedAll]
            || pair == [.lastTagMissing, .sentenceAfter]
    }
}

struct AnswerPiece: Sendable {
    var text: String
    var second = ""
    var tag: String?
    var label: String?
}

struct AnswerShape: Sendable {
    enum Numbering: Sendable { case none, replyPrefixes }

    var pieces: [AnswerPiece]
    var gap = "\n"
    var separated = false
    var numbering = Numbering.none
    var lead: String?
    var fence: String?
    var otherFences = ["```", "```text"]
    var before = "Here are the results:"
    var after = "Let me know which you prefer."
    var secondReplaces = false
    var wrapper: String?
    var pairedTag: String?
    var lastPieceFence: String?

    static let otherSeparators = ["***", "___", "———", "–––", "- - -", "* * *", "-----"]

    func written(_ deviations: Set<AnswerDeviation>, _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        let joiner = joiner(deviations, &random)
        var body = ""
        for (index, piece) in pieces.enumerated() {
            body += (index == 0 ? "" : joiner) + block(written(piece, index, deviations, &random), index, deviations)
        }
        var out = surrounded(fenced(body, deviations, &random), deviations)
        if deviations.contains(.extraBlankLines) { out = "\n\n" + out + "\n\n" }
        if deviations.contains(.crlf) { out = out.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: "\r\n") }
        return out
    }

    private func surrounded(_ answer: String, _ deviations: Set<AnswerDeviation>) -> String {
        var out = lead.map { $0 + "\n\n" + answer } ?? answer
        if deviations.contains(.sentenceBefore) { out = before + "\n" + out }
        if deviations.contains(.sentenceAfter) { out += "\n" + after }
        return out
    }

    private func joiner(_ deviations: Set<AnswerDeviation>, _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        let extra = deviations.contains(.extraBlankLines) ? "\n\n" : ""
        if pairedTag != nil, deviations.contains(.otherSeparator) {
            return "\n" + extra + (["---"] + Self.otherSeparators).randomElement(using: &random)! + "\n" + extra
        }
        guard separated else { return gap + extra }
        if deviations.contains(.separatorMissing) {
            let labelled = pieces.contains { $0.label != nil }
            return (labelled && Bool.random(using: &random) ? "\n" : "\n\n") + extra
        }
        var mark = "---"
        if deviations.contains(.otherSeparator) { mark = Self.otherSeparators.randomElement(using: &random) ?? mark }
        if deviations.contains(.spacesAround) { mark = "  " + mark + "  " }
        return "\n" + extra + mark + "\n" + extra
    }

    private func block(_ text: String, _ index: Int, _ deviations: Set<AnswerDeviation>) -> String {
        guard let lastPieceFence, index == pieces.count - 1, !deviations.contains(.fenceMissing) else { return text }
        let edge = deviations.contains(.spacesAround) ? "  " : ""
        let unclosed = deviations.contains(.fenceUnclosed) && !deviations.contains(.fencedAll)
        return edge + lastPieceFence + edge + "\n" + text + (unclosed ? "" : "\n" + edge + "```" + edge)
    }

    private func fenced(_ body: String, _ deviations: Set<AnswerDeviation>,
                        _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        var open = fence
        if deviations.contains(.fencedAll) || (open == nil && lastPieceFence == nil && deviations.contains(.fenceUnclosed)) {
            open = otherFences.randomElement(using: &random)
        }
        if deviations.contains(.fenceMissing) { open = nil }
        guard let open else { return body }
        return open + "\n" + body + (deviations.contains(.fenceUnclosed) ? "" : "\n```")
    }

    private func written(_ piece: AnswerPiece, _ index: Int, _ deviations: Set<AnswerDeviation>,
                         _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        var text = piece.text
        if deviations.contains(.multiline) { text = secondReplaces ? piece.second : text + "\n" + piece.second }
        let colon = (deviations.contains(.spacesAround) ? " " : "") + (deviations.contains(.fullWidthColon) ? "：" : ":")
        if let label = piece.label {
            return labelLine(label, index, colon, deviations, &random) + "\n" + text
        }
        if let tag = piece.tag {
            let between = deviations.contains(.tagAlone) ? "\n" : " "
            guard deviations.contains(.markedLabel) else { return tag + colon + between + text }
            let forms = ["**\(tag)\(colon)**", "\(index + 1). \(tag)\(colon)", "- \(tag)\(colon)"]
            let head = tag == "Title" ? forms[0] : forms.randomElement(using: &random) ?? forms[0]
            return head + between + text
        }
        if let pairedTag { return prefix(index, deviations, &random) + paired(text, pairedTag, index, deviations, &random) }
        if let wrapper, deviations.contains(.tagAlone) { return "<\(wrapper)>\n\(text)\n</\(wrapper)>" }
        return prefix(index, deviations, &random) + text
    }

    private func paired(_ text: String, _ tag: String, _ index: Int, _ deviations: Set<AnswerDeviation>,
                        _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        let names = deviations.contains(.tagCapitals) ? [tag.capitalized, tag.uppercased()] : [tag]
        let name = names.randomElement(using: &random) ?? tag
        let spaced = deviations.contains(.spacesAround)
        let opening = (spaced ? ["< \(name) >", "<\(name) >", "< \(name)>"] : ["<\(name)>"]).randomElement(using: &random)!
        let closing = (spaced ? ["< /\(name) >", "</ \(name)>", "</\(name) >"] : ["</\(name)>"]).randomElement(using: &random)!
        let edge = deviations.contains(.tagAlone) ? "\n" : ""
        let left = deviations.contains(.lastTagMissing) && index == pieces.count - 1
        return opening + edge + text + (left ? "" : edge + closing)
    }

    private func labelLine(_ label: String, _ index: Int, _ colon: String, _ deviations: Set<AnswerDeviation>,
                           _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        let name = deviations.contains(.tagAlone) ? "" : " " + label
        guard deviations.contains(.markedLabel) else { return "label" + colon + name }
        let number = index + 1
        let forms = [
            "**label\(colon)**\(name)", "**label**\(colon)\(name)", "**label\(colon)\(name)**", "\(number). label\(colon)\(name)",
            "\(number)) label\(colon)\(name)", "- label\(colon)\(name)", "label \(number)\(colon)\(name)",
        ]
        return forms.randomElement(using: &random) ?? forms[0]
    }

    private func prefix(_ index: Int, _ deviations: Set<AnswerDeviation>,
                        _ random: inout DraftsParserPropertyTests.Seeded) -> String {
        guard numbering == .replyPrefixes else { return "" }
        let number = index + 1, wide = deviations.contains(.fullWidthColon)
        if deviations.contains(.markedLabel) {
            let colon = wide ? "：" : ":"
            let forms = ["\(number). ", "**Option \(number)\(colon)** ", "Option \(number)\(colon) "]
            return forms.randomElement(using: &random) ?? forms[0]
        }
        return wide ? "选项\(number)：" : ""
    }
}
