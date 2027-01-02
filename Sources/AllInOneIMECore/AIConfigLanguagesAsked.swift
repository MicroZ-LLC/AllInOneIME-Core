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
                guard let language = change.value.string.flatMap(AIConfig.inputLanguage) else { return namesLanguages }
                return language == config.defaultInput || namesScript(language)
                    || LanguageVerbs(sentence).names(language) && (!onlyTranslates || asksForDefault)
                        && (asksForOrder ? asksForOrder(of: language) : becomesTheDefault(language, insteadOf: config.defaultInput))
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

        private func keepingInputLanguages(_ change: Change, inUse: [Language]) -> Change? {
            guard change.key == .setting(.inputLanguages), let codes = change.value.strings else { return change }
            let asked = codes.compactMap(AIConfig.inputLanguage)
            guard asked.count == codes.count, asked != inUse else { return change }
            let verbs = LanguageVerbs(sentence)
            let known = asked.filter { inUse.contains($0) || verbs.names($0) || namesScript($0) }
            let onlyAdds = verbs.onlyAdds && known.contains { verbs.names($0) && !inUse.contains($0) }
            let onlyTheNamedStay = verbs.onlyTheNamedStay && !onlyAdds && known.contains(where: verbs.names)
            let gone = inUse.filter { language in
                guard !known.contains(language) else { return false }
                guard verbs.names(language) else { return onlyTheNamedStay }
                let verb = verbs.verb(of: language)
                return verb == .removes || verb == nil && !onlyTheNamedStay
            }
            let stay = inUse.filter { !gone.contains($0) }
            let added = known.filter { !inUse.contains($0) }
            let firstIsAsked =
                known.first == stay.first || known.first.map(asksForOrder) ?? asksForOrder
                || takesTheFirstPlace(known.first, verbs, gone: gone, isMove: added.isEmpty && gone.isEmpty, from: inUse)
            let whole = stay.allSatisfy(known.contains) && firstIsAsked ? known : stay + added
            return whole.isEmpty || whole == inUse ? nil : Change(key: change.key, value: .array(whole.map { .string($0.rawValue) }))
        }

        private func takesTheFirstPlace(
            _ language: Language?, _ verbs: LanguageVerbs, gone: [Language], isMove: Bool, from inUse: [Language]
        ) -> Bool {
            guard let language, let first = inUse.first else { return true }
            guard inUse.contains(language) else {
                return gone.contains(first) && verbs.verb(of: language) != .adds && !verbs.enables(language)
            }
            return isMove
                && !Language.allCases.contains { verbs.names($0) && (verbs.enables($0) || [.adds, .keeps].contains(verbs.verb(of: $0))) }
        }

        private func becomesTheDefault(_ language: Language, insteadOf former: Language) -> Bool {
            let verbs = LanguageVerbs(sentence)
            guard !verbs.enables(language) else { return false }
            switch verbs.verb(of: language) {
            case .adds, .keeps: return false
            case .removes: return verbs.names(former) || !Language.allCases.contains { $0 != language && verbs.names($0) }
            case nil: return true
            }
        }

        func isAboutSomethingElse() -> Bool {
            guard !namesLanguages, !matches(Self.theseLanguages) else { return false }
            return matches(Self.countedThings)
                || AIConfigFit.words.contains { ![.inputLanguages, .outputLanguages].contains($0.key) && says($0.value) }
        }

        private var asksForOrder: Bool {
            asksForDefault || !translates && says(Self.defaultWords) || says(Self.orderWords) || matches(Self.oneAfterAnother)
        }

        private func asksForOrder(of language: Language) -> Bool {
            let verbs = LanguageVerbs(sentence)
            let isAddedOrKept = [.adds, .keeps].contains(verbs.verb(of: language)) || verbs.enables(language)
            guard asksForOrder, isAddedOrKept else { return asksForOrder }
            guard !matches(Self.sameDefault) else { return false }
            let ordering = LanguageVerbs.clauses(of: sentence).filter { LanguagesAsked($0).asksForOrder }
            return ordering.isEmpty || ordering.contains { LanguagesAsked($0).putsFirst(language) }
        }

        private func putsFirst(_ language: Language) -> Bool {
            let verbs = LanguageVerbs(sentence)
            return verbs.names(language) || !Language.allCases.contains(where: verbs.names) || says(Self.lastWords + Self.sequenceWords)
                || matches(Self.aheadOf)
        }

        private var namesLanguages: Bool {
            says(Self.names) || says(Self.languageWords)
                || [Self.hanNames, Self.shortNames, Self.codes, Self.codeList].contains(where: matches)
        }

        private var translates: Bool { says(Self.translatingWords) }

        private var onlyTranslates: Bool {
            guard says(AIConfigFit.words[.outputLanguages]) else { return false }
            let rest = LanguagesAsked(sentence.replacingOccurrences(of: Self.typedToTranslate, with: " ", options: Self.anyCase))
            return !rest.says(AIConfigFit.words[.inputLanguages]) && !rest.says(Self.typingWords)
        }

        private var asksForDefault: Bool {
            let rest = sentence.replacingOccurrences(of: Self.translationDefault, with: " ", options: Self.anyCase)
            return LanguagesAsked(rest).says(Self.defaultWords)
        }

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
            "印地", "北印", "语言", "語言", "语种", "語種", "双语", "雙語", "多语", "多語", "外语", "外語", "外文", "母语", "母語", "国语", "國語",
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

        static let defaultWords = [
            "default", "start", "默认", "默認", "预设", "預設", "デフォルト", "既定", "기본", "standard", "par défaut", "défaut", "predeterminad",
            "por defecto", "padrão",
        ]

        static let orderWords = [
            "first", "last", "front", "order", "reorder", "top", "primary", "main", "beginning", "before", "ahead", "end", "switch to",
            "为主", "為主", "在前", "切换到", "切換到", "先に", "上に", "제일 앞", "맨 처음", "nach vorne", "spitze", "en haut", "arriba",
            "最前", "最上", "前面", "前边", "前邊", "之前", "开头", "開頭", "置顶", "置頂", "首位", "首选", "首選", "第一", "优先", "優先",
            "顺序", "順序", "排序", "最后", "最後", "后面", "後面", "末尾", "主要", "先頭", "最初", "順番", "一番", "トップ", "メイン",
            "먼저", "첫", "맨 앞", "맨앞", "맨 위", "맨위", "순서", "우선", "주 언어", "맨 뒤", "맨뒤",
            "zuerst", "erste", "zuletzt", "reihenfolge", "oben", "anfang", "ende", "haupt",
            "premier", "première", "dernier", "ordre", "en tête", "début", "principal", "à la fin",
            "primer", "último", "orden", "principio", "al final", "primeir", "ordem", "início", "topo", "no fim",
        ]

        static let lastWords = [
            "last", "end", "最后", "最後", "后面", "後面", "末尾", "맨 뒤", "맨뒤", "zuletzt", "ende", "dernier", "à la fin", "último", "al final",
            "no fim",
        ]

        static let sequenceWords = [
            "order", "reorder", "顺序", "順序", "排序", "順番", "순서", "reihenfolge", "ordre", "orden", "ordem",
        ]

        static let sameDefault =
            #"(?i)(?:默认|默認|预设|預設)(?:的)?(?:语言|語言)?(?:不变|不變|不动|不動|别变|別變|保持)|(?:别|別|不要?)(?:改|动|動|换|換|变|變)(?:默认|默認|预设|預設)"#
            + #"|\b(?:don['’]t|do not|without) (?:chang\w*|touch\w*) the default|\bkeep the (?:current )?default\b|\bnot (?:first|(?:as )?(?:the )?default)\b"#

        static let aheadOf =
            #"(?i)\b(?:before|ahead|in front|above|over|instead|rather|not|no longer|nicht|plus|ya no|remov\w*|drop\w*|stop\w*|down|vor|statt|anstelle)\b"#
            + #"|(?i)n['’]t\b|\b(?:avant|devant|lieu|place d|place of|antes|delante|lugar de|vez d|frente)|从|從"#
            + #"|在(?!最).{2,6}(?:前|上)|[别別不]|代替|取代|取消|の前|より|代わり|(?<!맨 )(?<!맨)앞|대신|위에"#

        static let theseLanguages = #"(?i)\b(?:these|those|them|both)\b|[这這那][两兩些几幾二三]|它们|它們"#
        static let countedThings = #"(?i)\b(?:per|a|each) page\b|每[页頁行]|[0-9一二两兩三四五六七八九十] ?[个個行条條]"#
        static let oneAfterAnother = #"先[^,，。;；]{1,8}[后後]"#

        static let anyCase: String.CompareOptions = [.regularExpression, .caseInsensitive]

        static let typedToTranslate =
            #"(?<![,.;:!?])(?<!\band|\bbut|\bso|\bthen|^)\s+(?:that |which )?i(?:['’]m| am)? typ(?:e|ing)\b|\b(?:as|while) typing\b"#
            + #"|\btranslat\w* (?:(?:all|my|the|any|of) )*(?:typing|input)\b|\b(?:was|alles|wenn|während) ich (?:tippe|schreibe)\b"#
            + #"|\b(?:que|quand) j['’]écris\b|\b(?:que|mientras|cuando) escribo\b|\b(?:que|enquanto|quando) escrevo\b"#
            + #"|[边邊]打字|打字[边邊]|(?:打字?|输入|輸入)(?:出来|出來)?的(?:字|内容|內容|文字|东西|東西|话|話|中文|英文)"#
            + #"|(?:打字|输入|輸入)(?:时|時|的时候|的時候)?[,，]?(?:自动|自動|直接|就)?(?=翻|译|譯)"#

        static let translationDefault =
            #"\bdefault (?:translation|target|output)|\btranslat\w* by default|\bby default\b|(?:默认|默認|预设|預設)的?(?=翻|译|譯|输出|輸出)"#

        static let fasterWords = [
            "faster", "quicker", "speed up", "快一点", "快一點", "快点", "快點", "快些", "快一些", "更快", "加快", "调快", "調快", "速く", "빠르게", "더 빨리",
            "schneller", "plus vite", "plus rapide", "accélère", "más rápido", "mais rápido",
        ]

        static let slowerWords = [
            "slower", "slow down", "慢一点", "慢一點", "慢点", "慢點", "慢些", "慢一些", "更慢", "放慢", "调慢", "調慢", "遅く", "느리게", "더 천천히",
            "langsamer", "plus lent", "ralentis", "más lento", "mais lento",
        ]

        static let turningWords = [
            "too", "no", "not", "don't", "太", "不", "别", "別", "すぎ", "너무", "zu", "nicht", "trop", "pas", "demasiado", "muito", "não",
        ]

        static let addingHan = #"加(?!拿大|快|速|密|载|載)|[语語文]也|也(?:要|想|用|打|会|會)|[还還](?:想|需|用|打)|語も|어도"#
        static let letters: [Language: String] = [
            .english: "英", .chinese: "中(?!午|间|間)|[汉漢华華][语語]|(?<![韩韓英法外])[国國][语語]|普通[话話]|[Mm]andarin",
            .french: "法(?=语|語|文|[、和跟]?[中英韩韓])|(?<=[中英韩韓][、和跟]?)法",
            .korean: "韩|韓", .hindi: "印地|北印",
        ]
        static let hanNames = #"[中英日韩韓法德俄西葡意泰越粤粵汉漢][语語文]"#
        static let shortNames = #"[中英日韩韓法德俄西葡泰越粤粵][、和跟,，/+ ]?[中英日韩韓法德俄西葡泰越粤粵](?![午意间間])"#
        static let codes = #"(?<![A-Za-z0-9])(?:EN|ZH|CN|JA|JP|KO|KR|FR|DE|ES|PT|RU)(?![A-Za-z0-9])"#
        static let codeList = #"(?i)(?<![a-z0-9])(?:en|zh|ja|ko|fr|de|es|pt|ru|hi) ?[,、，/+] ?(?:en|zh|ja|ko|fr|de|es|pt|ru|hi)(?![a-z0-9])"#
    }
}
