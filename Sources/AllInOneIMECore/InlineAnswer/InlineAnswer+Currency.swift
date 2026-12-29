import Foundation

extension InlineAnswer {
    static let currency = Finder(kind: .currency) { line, setting in
        guard let rates = setting.rates, rates.isCurrent(at: setting.now),
            let typed = typedMoney(line, codes: { rates.perDollar[$0] != nil }),
            let target = target(of: typed, setting), let value = rates.convert(typed.amount, from: typed.source, to: target)
        else { return [] }
        return [Match(length: typed.length) { wording in about(value, target, wording).map(wording.added) }]
    }

    static func wantsRates(before: String, in setting: Setting) -> Bool {
        let whole = Autocomplete.caretLine(before)
        guard let last = whole.last, last.isLetter, TextLanguage.hasOwnRules(whole) else { return false }
        let line = InlineAnswerLine(whole.suffix(scanned), startsLine: whole.count <= scanned)
        return typedMoney(line, codes: worldCurrencies.contains).flatMap { target(of: $0, setting) } != nil
    }

    static func mayNeedRates(typed: String, in setting: Setting) -> Bool {
        let named = typed.drop {
            $0.isWhitespace || $0.isNumber || ".,，．'’".contains($0) || InlineAnswerLine.chineseNumerals.contains($0)
        }
        return wantsRates(before: typed, in: setting) || mayEndACurrency(String(named))
    }

    static func mayEndACurrency(_ typed: String) -> Bool {
        typed.indices.prefix(longestCurrency).contains { last in
            let rest = typed[typed.index(after: last)...]
            let goesOn = rest.first.map { $0.isWhitespace || !$0.isASCII } ?? true
            return goesOn && mayNameATarget(String(rest)) && isTheEndOfACurrency(String(typed[...last]))
        }
    }

    private static let longestCurrency = 24

    private static func isTheEndOfACurrency(_ typed: String) -> Bool {
        worldCurrencies.contains { $0.hasSuffix(typed) } || currencyCodes.keys.contains { $0.hasSuffix(typed) }
            || englishNames.contains { $0.hasSuffix(typed.lowercased()) }
    }

    static func mayNameATarget(_ afterMoney: String) -> Bool {
        let typed = afterMoney.drop(while: \.isWhitespace)
        return (intoInChinese + intoInEnglish).contains { into in
            let started = typed.lowercased()
            if into.hasPrefix(started) { return true }
            guard started.hasPrefix(into) else { return false }
            let target = typed.dropFirst(into.count).drop(while: \.isWhitespace)
            let isPartOfACode = target.count <= 3 && target.allSatisfy { $0.isASCII && $0.isUppercase }
            return isPartOfACode || currencyCodes.keys.contains { $0.hasPrefix(target) }
                || englishNames.contains { $0.hasPrefix(target.lowercased()) }
        }
    }

    private struct TypedMoney {
        var amount: Double
        var source: String
        var target: String?
        var length: Int
    }

    fileprivate static let englishNames = ["euro", "euros", "yen"]
    fileprivate static let intoInEnglish = ["to", "in"]
    fileprivate static let intoInChinese = ["换成", "換成", "兑换成", "兌換成", "兑", "兌", "兑换", "兌換"]

    private static func target(of typed: TypedMoney, _ setting: Setting) -> String? {
        let target = typed.target ?? currency(ofRegion: setting.region)
        return target == typed.source || typed.amount <= 0 ? nil : target
    }

    private static func typedMoney(_ typed: InlineAnswerLine, codes: (String) -> Bool) -> TypedMoney? {
        var line = typed
        guard let last = line.takeCurrency(codes) else { return nil }
        var named = line
        if named.takeInto(), let source = named.takeCurrency(codes), let amount = named.takeAmount() {
            return TypedMoney(amount: amount, source: source, target: last, length: named.length)
        }
        return line.takeAmount().map { TypedMoney(amount: $0, source: last, length: line.length) }
    }
}

extension InlineAnswerLine {
    fileprivate mutating func takeCurrency(_ codes: (String) -> Bool) -> String? {
        let start = self
        if let name = take(longestOf: InlineAnswer.currencyCodes.keys, exactly: true) ?? takeEnglishName() {
            guard let code = InlineAnswer.currencyCodes[name], codes(code) else { return nil }
            return code
        }
        self = start
        let code = String(characters[..<end].suffix(3))
        guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isUppercase }), codes(code) else { return nil }
        for _ in code { _ = last.map { take($0) } }
        return code
    }

    private mutating func takeEnglishName() -> String? { take(longestOf: InlineAnswer.englishNames) }

    fileprivate mutating func takeInto() -> Bool {
        let spaced = skipSpaces()
        if take(longestOf: InlineAnswer.intoInChinese) != nil {
            skipSpaces()
            return true
        }
        return spaced && take(longestOf: InlineAnswer.intoInEnglish) != nil && skipSpaces()
    }
}
