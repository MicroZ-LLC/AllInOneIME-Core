import Foundation

extension AIConfig {
    struct LanguageVerbs {
        enum Verb { case adds, keeps, removes }

        private typealias Found = (verb: Verb, range: Range<String.Index>)

        private let sentence: String
        private let restricting: String
        private let limits: String
        private let verbs: [Found]

        init(_ sentence: String) {
            self.sentence = sentence
            restricting = sentence.replacingOccurrences(of: Self.onlyRemoves, with: " ", options: LanguagesAsked.anyCase)
            limits = Self.clauses(of: restricting).filter { !LanguagesAsked($0).isAboutSomethingElse() }.joined(separator: "\n")
            let found = Self.patterns.enumerated().flatMap { order, pattern in
                Self.ranges(of: pattern.words, in: sentence).map { (order: order, verb: pattern.verb, range: $0) }
            }
            verbs = found.sorted { ($0.range.lowerBound, $0.order) < ($1.range.lowerBound, $1.order) }.reduce(into: [Found]()) {
                if $1.range.lowerBound >= $0.last?.range.upperBound ?? sentence.startIndex { $0.append(($1.verb, $1.range)) }
            }
        }

        func enables(_ language: Language) -> Bool {
            let words = Self.ranges(of: Self.enabling, in: sentence)
            return mentions(of: language).contains { mention in
                words.contains { word in
                    let between =
                        word.upperBound <= mention.lowerBound
                        ? sentence[word.upperBound..<mention.lowerBound]
                        : sentence[mention.upperBound..<max(word.lowerBound, mention.upperBound)]
                    return between.count <= 10 && Self.ranges(of: Self.clauseEnd + "|" + Self.joining, in: String(between)).isEmpty
                }
            }
        }

        func names(_ language: Language) -> Bool { !mentions(of: language).isEmpty }

        func verb(of language: Language) -> Verb? {
            mentions(of: language).sorted { $0.lowerBound < $1.lowerBound }.compactMap(verb(at:)).last
        }

        private func mentions(of language: Language) -> [Range<String.Index>] {
            let names = AIConfigFit.interfaceLanguages.map(language.name) + [language.displayName, language.englishName]
            let named = names.flatMap { Self.ranges(of: $0, in: sentence, [.caseInsensitive, .diacriticInsensitive]) }
            let short = [LanguagesAsked.letters[language], Self.codes[language]].compactMap { $0 }
            return named + short.flatMap { Self.ranges(of: $0, in: sentence, .regularExpression) }
        }

        var onlyTheNamedStay: Bool { removesTheOthers || !Self.ranges(of: Self.onlyStay, in: limits).isEmpty }

        var onlyAdds: Bool { !removesTheOthers && !Self.ranges(of: Self.onlyAdds, in: limits).isEmpty }

        private var removesTheOthers: Bool {
            !Self.ranges(of: Self.onlyThese, in: limits).isEmpty
                || restricting == sentence && Self.ranges(of: Self.others, in: sentence).contains { verb(at: $0) == .removes }
        }

        private func verb(at mention: Range<String.Index>) -> Verb? {
            let before = verbs.last { $0.range.upperBound <= mention.lowerBound }
            let after = verbs.first { $0.range.lowerBound >= mention.upperBound }
            return (comesFirst(mention, before: before, after: after) ? after ?? before : before ?? after)?.verb
        }

        private func comesFirst(_ mention: Range<String.Index>, before: Found?, after: Found?) -> Bool {
            guard let after else { return false }
            if !Self.ranges(of: Self.verbLast, in: sentence).isEmpty { return true }
            guard let before else { return true }
            let between = String(sentence[before.range.upperBound..<mention.lowerBound])
            if !Self.ranges(of: "[把将將]", in: between).isEmpty { return true }
            let inBetween = { (text: Substring) in !Self.ranges(of: Self.clauseEnd, in: String(text)).isEmpty }
            return sentence[mention].unicodeScalars.contains { $0.value >= 0x2E80 } && inBetween(between[...])
                && !inBetween(sentence[mention.upperBound..<after.range.lowerBound])
        }

        static func clauses(of text: String) -> [String] {
            let ends = ranges(of: clauseEnd + "|" + joining, in: text)
            let starts = [text.startIndex] + ends.map(\.upperBound)
            return zip(starts, ends.map(\.lowerBound) + [text.endIndex]).map { String(text[$0..<$1]) }
        }

        private static func ranges(
            of pattern: String, in text: String, _ options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        ) -> [Range<String.Index>] {
            var (found, from) = ([Range<String.Index>](), text.startIndex)
            while from < text.endIndex, let range = text.range(of: pattern, options: options, range: from..<text.endIndex), !range.isEmpty {
                found.append(range)
                from = range.upperBound
            }
            return found
        }
    }
}

extension AIConfig.LanguageVerbs {
    private static let patterns: [(verb: Verb, words: String)] = [
        (.removes, #"(?:don['’]?t|do not|stop|不要|不用|别|別|不)\s*(?:keep(?:ing)?|保留|留)"#),
        (.keeps, #"(?:don['’]?t|do not|never|without|不要|不用|别|別|不)\s*(?:remov|delet|drop|losing|replac|去掉|去除|删|刪|移除|拿掉|换|換)\w*"#),
        (.keeps, #"\bkeep|保留|留着|留著|留下|残し|残す|유지|남기|\bbehalt|\bgard|\bconserv|\bmant"#),
        (.removes, removing), (.removes, removingElsewhere),
        (.adds, #"\badd|\balso\b|\bplus\b(?! besoin)|还要|還要|追加|추가|hinzu|\bauch\b|\bajout|\baussi\b|\ba[nñ]ad|\bagreg|\badicion|\btamb[ié]"#),
        (.adds, LanguagesAsked.addingHan),
    ]

    private typealias LanguagesAsked = AIConfig.LanguagesAsked

    private static let removing =
        #"\b(?:remov|delet|drop|exclud|disabl|replac|swap)|\bget(?:ting)? rid|\btake (?:out|off|away)|\bturn(?:ing)? off|\bwithout\b"#
        + #"|\bno (?:longer|more)\b|\bno(?= (?:english|chinese|french|korean|hindi))|\bstop\b|\b(?:don['’]?t|do not) (?:want|need|use)"#
        + #"|\binstead of|\brather than|去掉|去除|删|刪|移除|不要|不用|不需要|不打|取消|关掉|關掉|拿掉|换掉|換掉|换成|換成|替换|替換|代替"#
        + #"|取代|别要|別要|改成|改为|改為|\bplus besoin\b|\bswitch(?:ing)? out|\boff the list"#

    private static let removingElsewhere =
        #"外し|外す|削除|消し|消す|消去|やめ|いらない|삭제|제거|빼|없애|\bentfern|\bl[oö]sch|\bohne\b|\bstatt\b|\bsupprim|\benl[eè]v"#
        + #"|\bretir|\bsans\b|\bau lieu|\bquit[ae]|\belimin|\bborr|\bsin\b|\btir[ae]|\bexclu|\bsem\b"#

    private static let onlyRemoves =
        #"\bonly (?:(?:want|need|have|wish) to |please )?(?:\#(removing))\w*|(?:\#(removing))\w* only\b"#
        + #"|\bonly (?:[\w-]+ ){1,3}(?:(?:should|must|can|needs? to|has to|is to) be |gets? )(?:remov|delet|drop|disabl|turned off)\w*"#
        + #"|[只仅僅](?:是|要|想|需要|需|能|会|會|把[^,，。;；\n留保]*?|将[^,，。;；\n留保]*?|將[^,，。;；\n留保]*?)*(?:\#(removing))"#

    private static let others =
        #"\bothers?\b|\bthe rest\b|\b(?:everything|all) else\b|其他|其它|其余|其餘|别的|別的|剩下|他の|ほかの|나머지|다른|\bandere|\bautres?\b"#
        + #"|\bdem[aá]s\b|\botr[ao]s\b|\boutr[ao]s\b"#

    private static let onlyThese = #"\bonly (?:keep|use|type|have)\b|\bkeep (?:only|just)\b|\bjust keep\b|只(?:留|保留|用|打)"#
    private static let onlyStay =
        #"(?<!\badd )\b(?:only|just)\b(?! (?:add|want to add|need to add|one|a )\b)|\bnothing else\b|\b(?:all but|except|apart from)\b"#
        + #"|(?<!加)[只仅僅](?!是?[想要]?(?:再|多)?加)|就(?:用|留|打)|除了|以外|だけ|のみ|[어글]만|\bnur\b|\bseulement\b|\buniquement\b"#
        + #"|\bs[oó]lo\b|\bsolamente\b|\bapenas\b|\bsomente\b|\bsó\b"#
    private static let onlyAdds =
        #"\b(?:only|just) (?:(?:want|need|like) to )?(?:enable|activate|turn (?:[\w-]+ )?on)\b"#
        + #"|[只仅僅]是?[想要]?(?:启用|啟用|开启|開啟|打开|打開)|\bnur\b.{1,24}(?:aktivier|hinzuf)"#
        + #"|\b(?:seulement|uniquement) (?:activ|ajout)|\b(?:s[oó]lo|solamente|apenas|somente|só) (?:a?c?tiv|a[nñ]ad|agreg|adicion|habilit)"#
    private static let verbLast = #"[ぁ-ヿ가-힣]|entfernen|l[oö]schen|hinzuf|behalten"#
    private static let enabling =
        #"\benabl\w*|\bturn(?:ing)?\b(?=.{0,14}\bon\b)|\bactivat\w*|\baktivier\w*|\bactive[rz]? l[ea]\b|启用|啟用|开启|開啟|有効|オンに|켜"#
    private static let joining =
        #"(?<!\b(?:all|everything|anything|nothing) )\bbut\b"#
        + #"|\b(?:and|then|und|aber|et|mais|y|pero|e|mas)\b|并且|並且|而且|然后|然後|并|並"#
    private static let clauseEnd = #"[,，;；.。!！?？\n]"#
    private static let codes: [Language: String] = [.english: "EN", .chinese: "ZH|CN", .french: "FR", .korean: "KO|KR"]
        .mapValues { "(?<![A-Za-z0-9])(?:\($0))(?![A-Za-z0-9])" }
}
