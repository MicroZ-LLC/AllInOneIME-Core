import Foundation

struct ToldMoney {
    var line: String
    var ownCurrency: String?

    func holds(_ asked: String) -> Bool {
        let numbers = ToldNumbers(line)
        guard let money = InlineAnswer.typedMoney(InlineAnswerLine(asked), codes: InlineAnswer.worldCurrencies.contains),
            let target = money.target ?? ownCurrency, let amount = numbers.only, amount.value == money.amount
        else { return false }
        let named = Self.names.found(in: numbers.characters, unknownSigns: Self.signs)
        guard named.contains(where: { Self.isTheSame($0.tag, money.source) }) else { return false }
        let rest = String(numbers.characters[amount.range.upperBound...]).lowercased()
        guard !Self.goesOn(rest), !Self.asksForMore.contains(where: rest.contains) else { return false }
        guard let last = named.last(where: { !Self.isTheSame($0.tag, money.source) }) else {
            return !Self.into.contains(where: rest.contains) && (target == ownCurrency || target == "CNY" && line.containsHan)
        }
        return Self.isTheSame(last.tag, target)
    }

    private static let yuanOrYen = "¥"
    private static let signs: Set<Character> = Set("$¥￥€£")
    private static let into = ["成", "兑", "兌", " in "]
    private static let asksForMore = [
        "一共", "总共", "總共", "合计", "合計", "加起来", "加起來", "每", "人均", "平摊", "平攤", "平分", "剩", "找零", "税", "稅", "小费", "小費", "折后", "折後", "total",
        "each",
        "tip", "split", "left", "tax", "off", "per person",
    ]

    private static func isTheSame(_ named: String, _ code: String) -> Bool {
        named == code || named == yuanOrYen && ["CNY", "JPY"].contains(code)
    }

    private static func goesOn(_ rest: String) -> Bool {
        let word = rest.drop(while: \.isWhitespace).prefix { $0.isLetter && !$0.isWide }
        return ["k", "m", "b", "thousand", "million", "billion", "hundred", "grand"].contains(word)
    }

    private static let names: ToldNames = {
        var tags = [
            "欧": "EUR", "歐": "EUR", "刀": "USD", "镑": "GBP", "鎊": "GBP", "元": "CNY", "块": "CNY", "塊": "CNY", "yuan": "CNY", "¥": yuanOrYen,
            "￥": yuanOrYen, "dollar": "USD", "dollars": "USD", "us dollars": "USD", "bucks": "USD", "pounds": "GBP", "quid": "GBP",
            "swiss francs": "CHF", "hong kong dollars": "HKD", "hk dollars": "HKD", "singapore dollars": "SGD", "australian dollars": "AUD",
            "aussie dollars": "AUD", "canadian dollars": "CAD", "taiwan dollars": "TWD", "new zealand dollars": "NZD", "korean won": "KRW",
            "baht": "THB", "rupees": "INR",
        ]
        for code in InlineAnswer.worldCurrencies { tags[code] = code }
        for (name, code) in InlineAnswer.currencyCodes { tags[name] = code }
        for currency in InlineAnswer.currencies where currency.sign != "¥" {
            tags[currency.sign.trimmingCharacters(in: .whitespaces)] = currency.code
        }
        return ToldNames(tags, onlyBehindANumber: ["欧", "歐", "刀", "镑", "鎊", "元", "块", "塊"])
    }()
}
