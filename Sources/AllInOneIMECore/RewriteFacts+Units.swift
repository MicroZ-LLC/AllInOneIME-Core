import Foundation

enum RewriteUnits {
    struct Measure: Equatable {
        var name: String
        var factor: Double = 1
    }

    struct Unit {
        var measure: Measure?
        var currency: String?
        var percent = false

        static func of(_ name: String, _ factor: Double = 1) -> Unit { Unit(measure: Measure(name: name, factor: factor)) }
        static func money(_ currency: String) -> Unit { Unit(currency: currency) }
    }

    static let yenSign = "¥"

    private static let groups: [(String, Unit)] = [
        ("% percent", Unit(percent: true)),
        ("元 块 塊 圆 块钱 塊錢 元钱 元錢 人民币 人民幣 RMB CNY yuan", .money("CNY")),
        ("美元 美金 dollar dollars bucks USD", .money("USD")),
        ("欧元 歐元 euro euros EUR", .money("EUR")),
        ("英镑 英鎊 pound pounds GBP", .money("GBP")),
        ("日元 日圆 日圓 円 yen JPY", .money("JPY")),
        ("港币 港幣 港元 HKD", .money("HKD")),
        ("秒 秒钟 秒鐘 second seconds sec secs", .of("second")),
        ("分钟 分鐘 minute minutes min mins", .of("minute")),
        ("小时 小時 个小时 個小時 钟头 鐘頭 个钟头 個鐘頭 个钟 個鐘 hour hours hr hrs h", .of("minute", 60)),
        ("刻钟 刻鐘", .of("minute", 15)),
        ("天 日 day days", .of("day")),
        ("周 週 个星期 個星期 星期 个礼拜 個禮拜 week weeks", .of("week")),
        ("个月 個月 month months", .of("month")),
        ("年 year years", .of("month", 12)),
        ("个 個 位 名 张 張 件 本 条 條 台 臺 份 杯 辆 輛 节 節 只 隻 套 家 间 間 项 項 封 篇 场 場 瓶 盒 箱 颗 顆 种 種 人", .of("count")),
        ("页 頁", .of("page")),
        ("层 層 楼 樓", .of("floor")),
        ("次 回 遍 趟", .of("times")),
        ("倍", .of("fold")),
        ("折", .of("discount")),
        ("岁 歲", .of("age")),
        ("公里 千米 km", .of("km")),
        ("米 m meter meters metre metres", .of("meter")),
        ("厘米 公分 cm", .of("cm")),
        ("毫米 mm", .of("mm")),
        ("英里 mile miles", .of("mile")),
        ("公斤 千克 kg", .of("kg")),
        ("斤", .of("jin")),
        ("克 g gram grams", .of("gram")),
        ("毫克 mg", .of("mg")),
        ("吨 噸 ton tons tonne tonnes", .of("ton")),
        ("毫升 ml mL", .of("ml")),
        ("升 L liter liters litre litres", .of("liter")),
        ("KB kb", .of("kilobyte")),
        ("MB mb", .of("megabyte")),
        ("GB gb", .of("gigabyte")),
        ("TB tb", .of("terabyte")),
        ("ms", .of("millisecond")),
        ("点 點 号 號", Unit()),
    ]

    private static let table: [String: Unit] = Dictionary(
        groups.flatMap { words, unit in
            words.split(separator: " ").map { (String($0), unit) }
        }, uniquingKeysWith: { first, _ in first })

    static let han = alternation(table.keys.filter { !isLatin($0) })
    static let latin: String = {
        let words = table.keys.filter { isLatin($0) && $0.count > 2 && $0 != $0.uppercased() }
        let symbols = table.keys.filter { isLatin($0) && !words.contains($0) }
        return "(?:(?i:\(alternation(words)))|\(alternation(symbols)))(?![A-Za-z])"
    }()
    static let pattern = "(?:%|\(latin)|\(han)(?![级級职職]))"

    static func unit(_ written: String?) -> Unit {
        guard let written = written?.trimmingCharacters(in: .whitespaces) else { return Unit() }
        return table[written] ?? table[written.lowercased()] ?? Unit()
    }

    private static func isLatin(_ word: String) -> Bool { word.allSatisfy { $0.isASCII && $0.isLetter } }

    private static func alternation(_ words: some Sequence<String>) -> String {
        "(?:" + words.sorted { ($0.count, $0) > ($1.count, $1) }.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")"
    }
}
