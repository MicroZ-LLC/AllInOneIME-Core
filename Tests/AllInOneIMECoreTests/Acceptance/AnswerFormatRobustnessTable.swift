import Testing
@testable import AllInOneIMECore

enum AnswerExpectation: Sendable {
    case choices(Int), whole, readOrWhole(Int)

    func allows(_ count: Int) -> Bool {
        switch self {
        case let .choices(expected): return count == expected
        case .whole: return count == 1
        case let .readOrWhole(expected): return count == expected || count == 1
        }
    }
}

struct AnswerFormat: Sendable, CustomTestStringConvertible {
    var name: String
    var prompts: [String]
    var shape: AnswerShape
    var values: [String]
    var deviations: [AnswerDeviation]
    var read: @Sendable (String, Bool) -> AnswerReading
    var expected: @Sendable (Set<AnswerDeviation>) -> AnswerExpectation
    var exact: [String: String] = [:]
    var words: [String]?
    var braces = false

    var testDescription: String { name }

    static let all: [AnswerFormat] = [chat, mail, other, aiVersions, questions, tags, translateMode, settings, doctor, issue,
                                      autocomplete, plain]

    private static let replyDeviations: [AnswerDeviation] = [
        .separatorMissing, .otherSeparator, .spacesAround, .extraBlankLines, .crlf, .fullWidthColon, .markedLabel, .fencedAll,
        .fenceUnclosed, .sentenceBefore, .sentenceAfter, .multiline,
    ]
    private static let replyShape = AnswerShape(
        pieces: [AnswerPiece(text: "Sounds great, see you at noon.", second: "Talk soon."),
                 AnswerPiece(text: "Noon works for me, thanks.", second: "Bring the slides."),
                 AnswerPiece(text: "Sure, I will book a table.", second: "Cheers.")],
        separated: true, numbering: .replyPrefixes, before: "Here are three options:", sentenceIsAPart: true)

    private static func replies(_ appClass: AppClass, _ name: String) -> AnswerFormat {
        AnswerFormat(name: name, prompts: ["Prompt.replySystem", "Prompt.replyRequest"], shape: replyShape,
                     values: replyShape.pieces.map(\.text), deviations: replyDeviations, read: AnswerReaders.replies(appClass),
                     expected: { appClass != .chat && $0.contains(.separatorMissing) ? .whole : .choices(3) })
    }

    static let chat = replies(.chat, "replies-chat")
    static let mail = replies(.mail, "replies-mail")
    static let other = replies(.other, "replies-other")

    private static let versionPieces = [
        AnswerPiece(text: "Dear Ann, the meeting moved to Friday.", second: "Kind regards.", label: "Formal"),
        AnswerPiece(text: "Meeting is on Friday now.", second: "Thanks.", label: "Short"),
        AnswerPiece(text: "Hi Ann, we will meet Friday instead!", second: "See you then.", label: "Warm"),
    ]

    static let aiVersions = AnswerFormat(
        name: "ai-command-versions", prompts: ["AICommand.system", "AICommand.request"],
        shape: AnswerShape(pieces: versionPieces, separated: true, fence: "```drafts", before: "Here are three versions:"),
        values: versionPieces.map(\.text), deviations: AnswerDeviation.allCases, read: AnswerReaders.aiVersions,
        expected: { found in
            let unclear = !found.isDisjoint(with: [.sentenceBefore, .sentenceAfter, .fenceUnclosed])
            return found.contains(.fencedAll) && unclear ? .readOrWhole(3) : .choices(3)
        })

    static let questions = AnswerFormat(
        name: "question-drafts",
        prompts: ["Prompt.draftsRule", "Prompt.sessionDraftsRule", "Prompt.commandSystem", "Prompt.commandRequest"],
        shape: AnswerShape(pieces: versionPieces.map { AnswerPiece(text: $0.text, second: $0.second) }, separated: true,
                           lead: "I made three versions.", fence: "```drafts"),
        values: versionPieces.map(\.text),
        deviations: [.separatorMissing, .otherSeparator, .spacesAround, .extraBlankLines, .crlf, .fencedAll, .fenceMissing,
                     .fenceUnclosed, .sentenceBefore, .sentenceAfter, .multiline],
        read: AnswerReaders.questionDrafts,
        expected: { found in
            found.isDisjoint(with: [.separatorMissing, .fencedAll, .fenceMissing, .fenceUnclosed]) ? .choices(3) : .whole
        })

    private static let tagDeviations: [AnswerDeviation] = [
        .spacesAround, .extraBlankLines, .crlf, .fullWidthColon, .markedLabel, .fencedAll, .fenceUnclosed, .sentenceBefore,
        .sentenceAfter, .tagAlone, .multiline,
    ]
    private static let tagPieces = [
        AnswerPiece(text: "I feel a bit unwell today.", second: "Sorry.", tag: "EN"),
        AnswerPiece(text: "Today I am not feeling great.", second: "Apologies.", tag: "EN"),
        AnswerPiece(text: "I am a little off today.", second: "Pardon.", tag: "EN"),
        AnswerPiece(text: "我今天身体有点不适。", second: "抱歉。", tag: "STYLE_POLISH"),
        AnswerPiece(text: "今天不舒服。", second: "见谅。", tag: "STYLE_CONCISE"),
    ]

    static let tags = AnswerFormat(
        name: "tagged-lines", prompts: ["Prompt.system", "Prompt.request"], shape: AnswerShape(pieces: tagPieces),
        values: tagPieces.map(\.text), deviations: tagDeviations,
        read: AnswerReaders.tagged(output: .english, translations: []), expected: { _ in .choices(5) })

    static let translateMode = AnswerFormat(
        name: "translate-mode", prompts: ["Prompt.translateModeSystem", "Prompt.translateModeRequest"],
        shape: AnswerShape(pieces: [AnswerPiece(text: "お疲れさまです。", second: "また明日。", tag: "JA")]),
        values: ["お疲れさまです。"], deviations: tagDeviations,
        read: AnswerReaders.tagged(output: nil, translations: [OutputLanguage("ja")]), expected: { _ in .choices(1) })

    private static let jsonDeviations: [AnswerDeviation] = [
        .extraBlankLines, .crlf, .fencedAll, .fenceUnclosed, .sentenceBefore, .sentenceAfter, .multiline,
    ]

    private static func json(_ compact: String, pretty: String) -> AnswerShape {
        AnswerShape(pieces: [AnswerPiece(text: compact, second: pretty)], otherFences: ["```", "```json"],
                    before: "Here is the answer:", after: "You can use {x} next time.", secondReplaces: true)
    }

    static let settings = AnswerFormat(
        name: "settings-json", prompts: ["AIConfigPrompt.system", "AIConfigPrompt.request"],
        shape: json(#"{"changes": [{"key": "candidateLayout", "value": "vertical"}, {"key": "typeOut", "value": true}], "note": "Done now."}"#,
                    pretty: "{\n  \"changes\": [\n    {\"key\": \"candidateLayout\", \"value\": \"vertical\"},\n\n"
                        + "    {\"key\": \"typeOut\", \"value\": true}\n  ],\n  \"note\": \"Done now.\"\n}"),
        values: ["candidateLayout \"vertical\"", "typeOut true"], deviations: jsonDeviations, read: AnswerReaders.settings,
        expected: { _ in .choices(2) },
        exact: ["candidateLayout": "candidateLayout \"vertical\"", "typeOut": "typeOut true"],
        words: ["candidateLayout", "vertical", "typeOut", "true", "Done", "now"], braces: true)

    static let doctor = AnswerFormat(
        name: "doctor-json", prompts: ["DoctorService.system", "DoctorService.ask"],
        shape: json(#"{"explanation": "The Chinese pack is missing.", "fixes": ["F1"]}"#,
                    pretty: "{\n  \"explanation\": \"The Chinese pack is missing.\",\n\n  \"fixes\": [\"F1\"]\n}"),
        values: ["The Chinese pack is missing."], deviations: jsonDeviations, read: AnswerReaders.doctor,
        expected: { _ in .choices(1) }, exact: ["0": "The Chinese pack is missing."],
        words: ["Chinese", "pack", "missing", "F1"], braces: true)

    private static let title = "Panel stays open after Shift Return"
    private static let body = "### What happened\n\nThe panel stayed on screen.\n\n### What you expected\n\nIt closes."

    static let issue = AnswerFormat(
        name: "issue-report", prompts: ["IssueDraft.system"],
        shape: AnswerShape(pieces: [AnswerPiece(text: title, tag: "Title"), AnswerPiece(text: body)], gap: "\n\n",
                           otherFences: ["```", "```markdown"], before: "Here is the bug report."),
        values: [title, body],
        deviations: [.spacesAround, .extraBlankLines, .crlf, .fullWidthColon, .markedLabel, .fencedAll, .fenceUnclosed,
                     .sentenceBefore, .sentenceAfter, .tagAlone],
        read: AnswerReaders.issue, expected: { _ in .choices(2) }, exact: ["title": title])

    static let autocomplete = AnswerFormat(
        name: "autocomplete", prompts: ["Prompt.autocompleteSystem", "Prompt.autocompleteRequest"],
        shape: AnswerShape(pieces: [AnswerPiece(text: " next Wednesday?")], wrapper: "continuation"),
        values: [" next Wednesday?"],
        deviations: [.extraBlankLines, .crlf, .fencedAll, .fenceUnclosed, .sentenceAfter, .tagAlone],
        read: AnswerReaders.autocomplete, expected: { _ in .choices(1) }, exact: ["s": " next Wednesday?"])

    static let plain = AnswerFormat(
        name: "plain-text-command", prompts: ["Prompt.editSystem", "Prompt.commandSystem", "Prompt.commandRequest"],
        shape: AnswerShape(pieces: [AnswerPiece(text: "The report is ready for review.", second: "Please reply by Friday.")]),
        values: ["The report is ready for review."],
        deviations: [.extraBlankLines, .crlf, .fencedAll, .fenceUnclosed, .sentenceBefore, .sentenceAfter, .multiline],
        read: AnswerReaders.plain, expected: { _ in .choices(1) })
}
