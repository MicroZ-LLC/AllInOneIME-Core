import Foundation

extension AIConfigService {
    public func ask(
        _ sentence: String, turns: [Refinement.Turn] = [], context: AIConfigPrompt.Context, tools: Tools? = nil,
        sendingInstead: (@Sendable (Provider) async -> Void)? = nil
    ) async throws -> Answer {
        var answer = try await modelsAnswer(sentence, turns: turns, context: context, tools: tools, sendingInstead: sendingInstead)
        let said = ([sentence] + turns.map(\.instruction)).joined(separator: "\n")
        let before = turns.last?.answer.versions.first.flatMap { try? AIConfig.parse($0.text).changes } ?? []
        let latest = AIConfig.LanguagesAsked(turns.last?.instruction ?? sentence)
        answer.text = AIConfig.LanguagesAsked(said).keeping(answer.text, context: context, latest: latest, proposed: before)
        return answer
    }
}

extension AIConfig {
    static func answer(_ changes: [Change]) -> String? {
        let list = changes.map { ["key": $0.key.path, "value": $0.value.foundation] as [String: Any] }
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        return (try? JSONSerialization.data(withJSONObject: ["changes": list], options: options)).map {
            String(decoding: $0, as: UTF8.self)
        }
    }

    static func readable(_ note: String, _ env: Environment) -> Bool {
        func isCJK(_ text: String) -> Bool { text.contains(where: AIConfigFit.Words.isCJK) }
        let interface = ["zh", "ja", "ko"].contains(String(env.language.prefix(2)))
        return note.contains(where: \.isLetter)
            && (env.typedText.isEmpty || [interface, isCJK(env.typedText)].contains(isCJK(note)))
    }

    struct LanguagesAsked {
        let sentence: String
        let words: AIConfigFit.Words
        let plainWords: AIConfigFit.Words

        init(_ sentence: String) {
            self.sentence = sentence
            words = AIConfigFit.Words(sentence)
            plainWords = AIConfigFit.Words(Self.withoutAccents(sentence))
        }

        func keeping(_ answer: String, context: AIConfigPrompt.Context, latest: LanguagesAsked, proposed: [Change]) -> String {
            guard let proposal = try? AIConfig.parse(answer) else { return answer }
            let typed = proposed.last { $0.key == .setting(.inputLanguages) }?.value.strings?.compactMap(AIConfig.inputLanguage)
            let changes = proposal.changes.compactMap { change -> Change? in
                let before = proposed.last { $0.key == change.key }
                if change == before { return change }
                guard latest.allows(change, config: context.config) else { return before }
                return latest.keepingInputLanguages(change, inUse: typed ?? context.config.inputLanguages)
            }
            let untouched = changes == proposal.changes
            if untouched, changes.isEmpty || proposal.note == nil { return answer }
            let kept = untouched || namesAnySetting(context) ? changes : []
            return AIConfig.answer(kept) ?? #"{"changes": []}"#
        }

        private func namesAnySetting(_ context: AIConfigPrompt.Context) -> Bool {
            namesLanguages || translates || !AIConfigFit.relevance([sentence], context: context).parts.isEmpty
        }

        private func allows(_ change: Change, config: Config) -> Bool {
            switch change.key {
            case .setting(.outputLanguages):
                return namesLanguages || translates || change.value.strings?.compactMap(AIConfig.outputLanguage) == config.outputLanguages
            case .setting(.defaultInput):
                return namesLanguages || change.value == .string(config.defaultInput.rawValue)
                    || change.value.string.flatMap(AIConfig.inputLanguage).map(namesScript) == true
            case .setting(.inputLanguages):
                return namesLanguages && !onlyTranslates
                    || addsNamedScripts(change.value.strings?.compactMap(AIConfig.inputLanguage), to: config.inputLanguages)
            case .setting(.typeOutRate):
                guard case let .number(rate) = change.value, !says(Self.turningWords) else { return true }
                let (faster, slower) = (says(Self.fasterWords), says(Self.slowerWords))
                return faster == slower || (faster ? rate >= config.typeOutRate : rate <= config.typeOutRate)
            default: return true
            }
        }

        private func addsNamedScripts(_ asked: [Language]?, to inUse: [Language]) -> Bool {
            guard let asked else { return false }
            return asked == inUse || inUse.allSatisfy(asked.contains) && asked.allSatisfy { inUse.contains($0) || namesScript($0) }
        }

        private func namesScript(_ language: Language) -> Bool { says(Self.scripts[language]) }

        private func keepingInputLanguages(_ change: Change, inUse: [Language]) -> Change {
            guard change.key == .setting(.inputLanguages), adds, let codes = change.value.strings else { return change }
            let asked = codes.compactMap(AIConfig.inputLanguage)
            let lost = inUse.filter { !asked.contains($0) }
            guard asked.count == codes.count, !lost.isEmpty, keeps || !lost.contains(where: names) else { return change }
            let whole = inUse + asked.filter { !inUse.contains($0) }
            return Change(key: change.key, value: .array(whole.map { .string($0.rawValue) }))
        }

        private func names(_ language: Language) -> Bool {
            says(AIConfigFit.interfaceLanguages.map(language.name) + [language.displayName, language.englishName])
                || Self.letters[language].map(matches) ?? false
        }

        private var namesLanguages: Bool {
            says(Self.names) || says(Self.languageWords)
                || [Self.hanNames, Self.shortNames, Self.codes, Self.codeList].contains(where: matches)
        }

        private var translates: Bool { says(Self.translatingWords) }

        private var onlyTranslates: Bool {
            says(AIConfigFit.words[.outputLanguages]) && !says(AIConfigFit.words[.inputLanguages]) && !says(Self.typingWords)
        }

        private var adds: Bool { says(Self.addingWords) || matches(Self.addingHan) }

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
            "普通话", "普通話", "华语", "華語", "简体", "簡體", "繁体", "繁體", "简中", "簡中", "繁中", "正體",
            "言語", "バイリンガル", "언어", "sprache", "langue", "idioma", "lengua", "língua", "linguagem",
        ]

        static let translatingWords = [
            "translat", "翻译", "翻譯", "译成", "譯成", "译为", "譯為", "翻訳", "번역", "übersetz", "tradu",
        ]

        static let scripts: [Language: [String]] = [.chinese: ["pinyin", "拼音"], .korean: ["hangul", "한글"]]

        static let typingWords = [
            "type", "types", "typing", "打字", "打中", "打英", "打法", "打韩", "打韓", "tippe", "schreibe", "j'écris", "escribo", "escrevo",
        ]

        static let addingWords = [
            "add", "also", "as well", "too", "还要", "還要", "追加", "추가", "hinzu", "auch", "ajout", "aussi", "añad", "agreg",
            "también", "adicion", "também",
        ]

        static let fasterWords = [
            "faster", "quicker", "speed up", "快一点", "快一點", "快点", "快點", "快些", "快一些", "更快", "加快", "调快", "調快", "速く", "빠르게", "더 빨리",
            "schneller", "plus vite", "plus rapide", "accélère", "más rápido", "mais rápido",
        ]

        static let slowerWords = [
            "slower", "slow down", "慢一点", "慢一點", "慢点", "慢點", "慢些", "慢一些", "更慢", "放慢", "调慢", "調慢", "遅く", "느리게", "더 천천히",
            "langsamer", "plus lent", "ralentis", "más lento", "mais lento",
        ]

        static let turningWords = [
            "too", "not", "don't", "太", "不", "别", "別", "すぎ", "너무", "zu", "nicht", "trop", "pas", "demasiado", "muito", "não",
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
