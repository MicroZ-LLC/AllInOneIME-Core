import Foundation

struct ToldMoney {
    var line: String
    var ownCurrency: String?

    func holds(_ asked: String) -> Bool {
        let numbers = ToldNumbers(line)
        guard let money = InlineAnswer.typedMoney(InlineAnswerLine(asked), codes: InlineAnswer.worldCurrencies.contains),
            isTheYenOrYuanMeant(money.source), let target = money.target ?? ownCurrency, let amount = numbers.only,
            amount.value == money.amount
        else { return false }
        let named = Self.names.found(in: numbers.characters, unknownSigns: Self.signs)
        guard named.contains(where: { Self.isTheSame($0.tag, money.source) && isBeside(amount.range, $0.range, numbers.characters) })
        else { return false }
        let ask = PlainAsk(characters: numbers.characters, amount: amount.range, names: named)
        guard ask.isAllThatFollows, ask.isForOne else { return false }
        guard money.source != "GBP" || !["weigh", "weight", "重"].contains(where: line.lowercased().contains) else { return false }
        guard let last = named.last(where: { !Self.isTheSame($0.tag, money.source) }) else {
            return target == ownCurrency || target == "CNY" && line.containsHan
        }
        return Self.isTheSame(last.tag, target)
    }

    private func isTheYenOrYuanMeant(_ source: String) -> Bool {
        guard line.contains(where: "¥￥".contains), ["CNY", "JPY"].contains(source) else { return true }
        let text = line.lowercased()
        let isInJapan = Self.japan.contains(where: text.contains) || ownCurrency == "JPY"
        let isInChina = Self.china.contains(where: text.contains) || line.containsHan || ownCurrency == "CNY"
        return source == "JPY" ? isInJapan : isInChina && !isInJapan
    }

    private static let japan = ["japan", "tokyo", "osaka", "kyoto", "日本", "东京", "東京", "大阪", "京都", "日元", "日圆", "日圓", "yen", "jpy"]
    private static let china = ["china", "beijing", "shanghai", "shenzhen", "guangzhou", "yuan", "rmb", "cny", "taobao"]

    static func namesTwoCurrencies(_ line: String) -> Bool {
        let named = Set(names.found(in: Array(line), unknownSigns: signs).map(\.tag))
        return named.count > 1 && !named.isSubset(of: ["CNY", yuanOrYen])
    }

    private func isBeside(_ amount: Range<Int>, _ name: Range<Int>, _ characters: [Character]) -> Bool {
        let between = min(amount.upperBound, name.upperBound)..<max(amount.lowerBound, name.lowerBound)
        return characters[between].allSatisfy(\.isWhitespace)
    }

    private static let yuanOrYen = "¥"
    private static let signs: Set<Character> = Set("$¥￥€£")

    private static func isTheSame(_ named: String, _ code: String) -> Bool {
        named == code || named == yuanOrYen && ["CNY", "JPY"].contains(code)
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
