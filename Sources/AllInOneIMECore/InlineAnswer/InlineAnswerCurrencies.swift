import Foundation

extension InlineAnswer {
    struct Currency: Sendable {
        var code: String
        var names: [String]
        var unit: Words
        var sign: String
        var smallLetters = false
    }

    static let currencies = [
        Currency(code: "USD", names: ["美元", "美金"], unit: Words("USD", "美元"), sign: "$", smallLetters: true),
        Currency(code: "CNY", names: ["人民币", "人民幣"], unit: Words("CNY", "元", "人民幣"), sign: "¥", smallLetters: true),
        Currency(code: "EUR", names: ["欧元", "歐元", "euro", "euros"], unit: Words("EUR", "欧元", "歐元"), sign: "€", smallLetters: true),
        Currency(
            code: "JPY", names: ["日元", "日圆", "日圓", "日币", "日幣", "yen"], unit: Words("JPY", "日元", "日圓"), sign: "¥", smallLetters: true),
        Currency(code: "GBP", names: ["英镑", "英鎊"], unit: Words("GBP", "英镑", "英鎊"), sign: "£", smallLetters: true),
        Currency(code: "HKD", names: ["港币", "港幣", "港元"], unit: Words("HKD", "港币", "港幣"), sign: "HK$", smallLetters: true),
        Currency(code: "TWD", names: ["新台币", "新台幣", "台币", "台幣"], unit: Words("TWD", "新台币", "新台幣"), sign: "NT$", smallLetters: true),
        Currency(code: "KRW", names: ["韩元", "韓元", "韩币", "韓幣"], unit: Words("KRW", "韩元", "韓元"), sign: "₩", smallLetters: true),
        Currency(code: "SGD", names: ["新加坡元", "新币", "新幣"], unit: Words("SGD", "新加坡元"), sign: "S$", smallLetters: true),
        Currency(code: "AUD", names: ["澳元", "澳币", "澳幣"], unit: Words("AUD", "澳元"), sign: "A$", smallLetters: true),
        Currency(code: "CAD", names: ["加元", "加币", "加幣"], unit: Words("CAD", "加元"), sign: "C$", smallLetters: true),
        Currency(code: "CHF", names: ["瑞士法郎"], unit: Words("CHF", "瑞士法郎"), sign: "CHF "),
        Currency(code: "THB", names: ["泰铢", "泰銖"], unit: Words("THB", "泰铢", "泰銖"), sign: "฿"),
        Currency(code: "INR", names: ["卢比", "盧比"], unit: Words("INR", "卢比", "盧比"), sign: "₹"),
        Currency(code: "RUB", names: ["卢布", "盧布"], unit: Words("RUB", "卢布", "盧布"), sign: "₽"),
    ]

    static let currencyCodes: [String: String] = {
        var codes = ["RMB": "CNY", "rmb": "CNY"]
        for currency in currencies {
            for name in currency.names { codes[name] = currency.code }
            if currency.smallLetters { codes[currency.code.lowercased()] = currency.code }
        }
        return codes
    }()

    static let worldCurrencies = Set(Locale.commonISOCurrencyCodes).union(currencies.map(\.code))
    private static let withoutDecimals: Set = ["JPY", "KRW", "VND", "IDR", "CLP", "ISK"]

    static func currency(ofRegion region: String) -> String? {
        region.isEmpty ? nil : Locale(identifier: "en_\(region.uppercased())").currency?.identifier
    }

    static func about(_ value: Double, _ code: String, _ wording: Wording) -> String? {
        let decimals = value >= 100 || withoutDecimals.contains(code) ? 0 : 2
        let rounded = decimals == 0 ? value.rounded() : (value * 100).rounded() / 100
        guard rounded > 0, rounded < 1e15 else { return nil }
        let currency = currencies.first { $0.code == code }
        guard wording.isChinese else {
            let sign = currency?.sign ?? "\(code) "
            return "≈ \(sign)\(grouped(rounded, decimals: rounded == rounded.rounded() ? 0 : 2))"
        }
        let unit = currency?.unit[wording] ?? code, about = wording == .traditional ? "約" : "约"
        guard rounded >= 100_000 else { return "\(about) \(Arithmetic.format(rounded)) \(unit)" }
        let big = rounded >= 99_999_950 ? (1e8, "亿", "億") : (1e4, "万", "萬")
        return "\(about) \(twoDecimals(exact(value / big.0))) \(wording == .traditional ? big.2 : big.1)\(unit)"
    }

    private static func grouped(_ value: Double, decimals: Int) -> String {
        let parts = String(format: "%.\(decimals)f", value).split(separator: ".").map(String.init)
        guard let whole = parts.first else { return "" }
        var groups = "", left = whole.count
        for digit in whole {
            if !groups.isEmpty, left % 3 == 0 { groups += "," }
            groups.append(digit)
            left -= 1
        }
        return ([groups] + parts.dropFirst()).joined(separator: ".")
    }
}
