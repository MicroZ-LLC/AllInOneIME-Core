import Foundation

extension AIConfigService {
    public func ask(
        _ sentence: String, turns: [Refinement.Turn] = [], context: AIConfigPrompt.Context, tools: Tools? = nil,
        sendingInstead: (@Sendable (Provider) async -> Void)? = nil
    ) async throws -> Answer {
        var answer = try await modelsAnswer(sentence, turns: turns, context: context, tools: tools, sendingInstead: sendingInstead)
        let said = ([sentence] + turns.map(\.instruction)).joined(separator: "\n")
        answer.text = AIConfig.LanguagesAsked(said, followsUp: !turns.isEmpty).keeping(answer.text, context: context)
        return answer
    }
}

extension AIConfig {
    static func answer(_ changes: [Change]) -> String {
        let list = changes.map { #"{"key": \#(JSONValue.string($0.key.path).json), "value": \#($0.value.json)}"# }
        return #"{"changes": [\#(list.joined(separator: ", "))]}"#
    }

    static func withoutNoteThatItIsDone(_ answer: String, _ proposal: Proposal) -> String {
        guard !proposal.changes.isEmpty, let note = proposal.note?.lowercased() else { return answer }
        let saysNot =
            note.range(of: negationPattern, options: .regularExpression) != nil
            || (negationCJK + leftOutWords).contains(where: note.contains)
        return saysNot ? answer : Self.answer(proposal.changes)
    }

    static let leftOutWords = ["cannot", "unable", "无法", "無法", "できません", "할 수 없", "없습니다", "impossible", "imposible", "impossível"]

    struct LanguagesAsked {
        let sentence: String
        let words: AIConfigFit.Words
        let plainWords: AIConfigFit.Words
        let followsUp: Bool

        init(_ sentence: String, followsUp: Bool = false) {
            self.sentence = sentence
            self.followsUp = followsUp
            words = AIConfigFit.Words(sentence)
            plainWords = AIConfigFit.Words(Self.withoutAccents(sentence))
        }

        func keeping(_ answer: String, context: AIConfigPrompt.Context) -> String {
            guard let proposal = try? AIConfig.parse(answer) else { return answer }
            let allowed = proposal.changes.filter { allows($0, config: context.config) }
            let changes = allowed.map { keepingInputLanguages($0, config: context.config) }
            guard changes != proposal.changes else { return AIConfig.withoutNoteThatItIsDone(answer, proposal) }
            let kept = namesAnySetting(context) ? changes : []
            return AIConfig.answer(kept)
        }

        private func namesAnySetting(_ context: AIConfigPrompt.Context) -> Bool {
            namesLanguages || !AIConfigFit.relevance([sentence], context: context).parts.isEmpty
        }

        private func allows(_ change: Change, config: Config) -> Bool {
            switch change.key {
            case .setting(.outputLanguages):
                return namesLanguages || change.value.strings?.compactMap(AIConfig.outputLanguage) == config.outputLanguages
            case .setting(.defaultInput):
                return namesLanguages || change.value == .string(config.defaultInput.rawValue)
            case .setting(.inputLanguages):
                return namesLanguages && !onlyTranslates
                    || change.value.strings?.compactMap(AIConfig.inputLanguage) == config.inputLanguages
            default: return true
            }
        }

        private func keepingInputLanguages(_ change: Change, config: Config) -> Change {
            guard change.key == .setting(.inputLanguages), adds, let codes = change.value.strings else { return change }
            let asked = codes.compactMap(AIConfig.inputLanguage)
            let lost = config.inputLanguages.filter { !asked.contains($0) }
            guard asked.count == codes.count, !lost.isEmpty, keeps || !lost.contains(where: names) else { return change }
            let whole = config.inputLanguages + asked.filter { !config.inputLanguages.contains($0) }
            return Change(key: change.key, value: .array(whole.map { .string($0.rawValue) }))
        }

        private func names(_ language: Language) -> Bool {
            says(AIConfigFit.interfaceLanguages.map(language.name) + [language.displayName, language.englishName])
                || Self.letters[language].map(matches) ?? false
        }

        private var namesLanguages: Bool {
            says(Self.names) || says(Self.languageWords) || says(AIConfigFit.words[.outputLanguages])
                || says(AIConfigFit.words[.inputLanguages])
                || [Self.hanNames, Self.shortNames, Self.codes, Self.codeList].contains(where: matches)
        }

        private var onlyTranslates: Bool {
            says(AIConfigFit.words[.outputLanguages]) && !says(AIConfigFit.words[.inputLanguages]) && !says(Self.typingWords)
        }

        private var adds: Bool { !followsUp && (says(Self.addingWords) || matches(Self.addingHan)) }

        private var keeps: Bool { says(Self.keepingWords) }

        private func says(_ any: [String]?) -> Bool {
            any?.contains { words.contains($0) || plainWords.contains(Self.withoutAccents($0)) } ?? false
        }

        private func matches(_ pattern: String) -> Bool { sentence.range(of: pattern, options: .regularExpression) != nil }

        private static func withoutAccents(_ text: String) -> String {
            text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        }

        static let names = Array(Set(AIConfigFit.languageNames + OutputLanguage.catalog.map { $0.name(in: $0.code).lowercased() }))

        static let languageWords = [
            "language", "lingual", "bilingual", "multilingual", "mandarin", "cantonese",
            "语言", "語言", "语种", "語種", "双语", "雙語", "多语", "多語", "外语", "外語", "外文", "母语", "母語", "国语", "國語",
            "普通话", "普通話", "华语", "華語", "简体", "簡體", "繁体", "繁體",
            "言語", "バイリンガル", "언어", "sprache", "langue", "idioma", "lengua", "língua", "linguagem",
        ]

        static let typingWords = [
            "type", "types", "typing", "打字", "打中", "打英", "打法", "打韩", "打韓", "tippe", "schreibe", "j'écris", "escribo", "escrevo",
        ]

        static let addingWords = [
            "add", "also", "as well", "too", "还要", "還要", "追加", "추가", "hinzu", "auch", "ajout", "aussi", "añad", "agreg",
            "también", "adicion", "também",
        ]

        static let keepingWords = ["keep", "保留", "留着", "留著", "残し", "유지", "behalt", "gard", "conserv", "mant"]

        static let addingHan = #"加(?!拿大|快|速|密|载|載)|語も|어도"#
        static let letters: [Language: String] = [.english: "英", .chinese: "中(?!午|间|間)|汉语|漢語", .french: "法(?=语|語|文)", .korean: "韩|韓"]
        static let hanNames = #"[中英日韩韓法德俄西葡意泰越粤粵汉漢][语語文]"#
        static let shortNames = #"[中英日韩韓法德俄西葡泰越粤粵][、和跟,，/+ ]?[中英日韩韓法德俄西葡泰越粤粵](?![午意间間])"#
        static let codes = #"(?<![A-Za-z0-9])(?:EN|ZH|CN|JA|JP|KO|KR|FR|DE|ES|PT|RU)(?![A-Za-z0-9])"#
        static let codeList = #"(?i)(?<![a-z0-9])(?:en|zh|ja|ko|fr|de|es|pt|ru|hi) ?[,、，/+] ?(?:en|zh|ja|ko|fr|de|es|pt|ru|hi)(?![a-z0-9])"#
    }
}
