import Foundation
@testable import AllInOneIMECore

struct AnswerRow: Sendable {
    var key: String
    var text: String
    var finished: Bool
}

struct AnswerReading: Sendable {
    var rows: [AnswerRow]
    var aside = ""

    static func numbered(_ texts: [String], finished: (Int) -> Bool, aside: String = "") -> AnswerReading {
        AnswerReading(rows: texts.enumerated().map { AnswerRow(key: "\($0.offset)", text: $0.element, finished: finished($0.offset)) },
                      aside: aside)
    }
}

enum AnswerReaders {
    static func replies(_ text: String, final: Bool) -> AnswerReading {
        let lines = ReplyParser.parse(text, isFinal: final)
        return .numbered(lines.map(\.text), finished: { lines[$0].isComplete })
    }

    static func aiVersions(_ text: String, final: Bool) -> AnswerReading {
        let whole = final ? Converter.whole(text, ai: true, stopReason: nil) ?? "" : text
        let lines = Converter.lines(whole, drafts: true, unfenced: true, complete: final)
        let round = AICommand.round(question: "q", written: lines, complete: final)
        let texts = round.versions.map { AICommand.labelled($0).text }
        return .numbered(texts, finished: { final || $0 < texts.count - 1 }, aside: round.answer)
    }

    static func questionDrafts(_ text: String, final: Bool) -> AnswerReading {
        let whole = final ? Converter.whole(text, ai: false, stopReason: nil) ?? "" : text
        let parsed = QuestionChat.Drafts.parse(Converter.lines(whole, drafts: true, complete: final), complete: final)
        guard !parsed.versions.isEmpty else { return .numbered([parsed.answer], finished: { _ in final }) }
        return .numbered(parsed.versions, finished: { _ in true }, aside: parsed.answer)
    }

    static func tagged(output: OutputLanguage?, translations: [OutputLanguage]) -> @Sendable (String, Bool) -> AnswerReading {
        { text, final in
            let result = final ? Converter.finalResult(text, stopReason: nil, output: output, translations: translations)
                : CandidateParser.parse(text, isFinal: false, output: output, translations: translations)
            var rows = result.versions.enumerated().map { AnswerRow(key: "v\($0.offset)", text: $0.element.text,
                                                                    finished: $0.element.isComplete) }
            rows += result.translations.map { AnswerRow(key: "t-" + $0.language.code, text: $0.line.text, finished: $0.line.isComplete) }
            rows += result.rewrites.map { AnswerRow(key: "r-" + $0.style, text: $0.line.text, finished: $0.line.isComplete) }
            return AnswerReading(rows: rows)
        }
    }

    static func settings(_ text: String, final: Bool) -> AnswerReading {
        guard let proposal = try? AIConfig.parse(AIConfigPrompt.canonical(text)) else { return AnswerReading(rows: []) }
        let rows = proposal.changes.map { AnswerRow(key: $0.key.path, text: $0.key.path + " " + $0.value.json, finished: true) }
        return AnswerReading(rows: rows, aside: proposal.note ?? "")
    }

    static func doctor(_ text: String, final: Bool) -> AnswerReading {
        let findings = Doctor.findings(DoctorTests().facts { $0.packs = [.chinese: .missing] }, chinese: false)
        let answer = DoctorService.parse(text, findings: findings)
        return .numbered([answer.explanation], finished: { _ in final },
                         aside: answer.fixes.map { "F\($0 + 1)" }.joined(separator: " "))
    }

    static func issue(_ text: String, final: Bool) -> AnswerReading {
        let parsed = IssueDraft.parse(text)
        let body = parsed.body.replacingOccurrences(of: "\r\n", with: "\n")
        let rows = [("title", parsed.title), ("body", body)].filter { !$0.1.isEmpty }
        return AnswerReading(rows: rows.map { AnswerRow(key: $0.0, text: $0.1, finished: final) })
    }

    static func autocomplete(_ text: String, final: Bool) -> AnswerReading {
        guard final || Autocomplete.isEnough(text) else { return AnswerReading(rows: []) }
        let suggestion = Autocomplete.trimmed(text, before: "Can we push the deadline to")
        if final, suggestion == nil { return AnswerReading(rows: []) }
        return AnswerReading(rows: [AnswerRow(key: "s", text: suggestion ?? "", finished: true)])
    }

    static func script(_ text: String, final: Bool) -> AnswerReading {
        guard let answer = try? ScriptAnswer.read(text, typesLatin: true) else { return AnswerReading(rows: []) }
        switch answer {
        case .keep: return AnswerReading(rows: [AnswerRow(key: "keep", text: "keep", finished: true)])
        case let .cannot(reason): return AnswerReading(rows: [AnswerRow(key: "cannot", text: reason, finished: true)])
        case let .draft(draft):
            let title = [draft.manifest.summary?.en, draft.manifest.summary?.zh].compactMap { $0 }.joined(separator: " / ")
            let code = draft.source.hasSuffix("\n") ? String(draft.source.dropLast()) : draft.source
            let rows = [("name", draft.name), ("title", title), ("icon", draft.manifest.icon ?? ""),
                        ("hosts", draft.hosts.joined(separator: ", ")), ("tries", draft.tries.joined(separator: " | ")), ("code", code)]
            return AnswerReading(rows: rows.map { AnswerRow(key: $0.0, text: $0.1, finished: true) })
        }
    }

    static func plain(_ text: String, final: Bool) -> AnswerReading {
        let result = Converter.commandResult(text, drafts: false, unfenced: false, complete: final, redaction: nil)
        return .numbered(result.versions.map(\.text).filter { !$0.isEmpty }, finished: { _ in final })
    }
}
