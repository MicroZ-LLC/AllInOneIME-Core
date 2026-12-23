import Foundation

extension InlineAnswer {
    struct NamedZone: Sendable {
        var names: [String]
        var identifier: String?
        var hours: Double = 0
        var isAmbiguousInChinese = false
        var isChineseName = false

        var zone: TimeZone? {
            identifier.map { TimeZone(identifier: $0) } ?? TimeZone(secondsFromGMT: Int(hours * 3600))
        }

        static func fixed(_ names: String..., hours: Double, isAmbiguousInChinese: Bool = false) -> NamedZone {
            NamedZone(names: names, hours: hours, isAmbiguousInChinese: isAmbiguousInChinese)
        }

        static func city(_ names: String..., in identifier: String) -> NamedZone { NamedZone(names: names, identifier: identifier) }

        static func chinese(_ names: String..., in identifier: String) -> NamedZone {
            NamedZone(names: names.flatMap { [$0 + "时间", $0 + "時間"] }, identifier: identifier, isChineseName: true)
        }
    }

    static let beijing = "Asia/Shanghai"

    static let zones: [NamedZone] = [
        .city("PT", in: "America/Los_Angeles"), .fixed("PST", hours: -8), .fixed("PDT", hours: -7),
        .city("MT", in: "America/Denver"), .fixed("MST", hours: -7), .fixed("MDT", hours: -6),
        .city("CT", in: "America/Chicago"), .fixed("CST", hours: -6, isAmbiguousInChinese: true), .fixed("CDT", hours: -5),
        .city("ET", in: "America/New_York"), .fixed("EST", hours: -5), .fixed("EDT", hours: -4),
        .fixed("GMT", "UTC", hours: 0), .fixed("BST", hours: 1), .fixed("CET", hours: 1), .fixed("CEST", hours: 2),
        .fixed("IST", hours: 5.5), .fixed("SGT", "HKT", hours: 8), .fixed("JST", "KST", hours: 9),
        .fixed("AEST", hours: 10), .fixed("AEDT", hours: 11),
        .chinese("北京", "中国", "中國", in: beijing),
        .chinese("美西", "美国西部", "美國西部", "太平洋", "洛杉矶", "洛杉磯", "旧金山", "舊金山", "西雅图", "西雅圖", in: "America/Los_Angeles"),
        .chinese("美东", "美東", "美国东部", "美國東部", "纽约", "紐約", in: "America/New_York"),
        .chinese("美中", "美国中部", "美國中部", "芝加哥", in: "America/Chicago"),
        .chinese("美国山地", "美國山地", "丹佛", in: "America/Denver"),
        .chinese("格林威治", "格林尼治", "世界标准", "世界標準", in: "GMT"),
        .chinese("英国", "英國", "伦敦", "倫敦", in: "Europe/London"),
        .chinese("巴黎", in: "Europe/Paris"), .chinese("柏林", in: "Europe/Berlin"),
        .chinese("日本", "东京", "東京", in: "Asia/Tokyo"), .chinese("韩国", "韓國", "首尔", "首爾", in: "Asia/Seoul"),
        .chinese("新加坡", in: "Asia/Singapore"), .chinese("香港", in: "Asia/Hong_Kong"),
        .chinese("台北", "臺北", "台湾", "台灣", in: "Asia/Taipei"), .chinese("印度", in: "Asia/Kolkata"),
        .chinese("悉尼", "雪梨", in: "Australia/Sydney"),
    ]

    private static let cityNames: [String: Words] = [
        beijing: Words("Beijing", "北京时间", "北京時間"),
        "Asia/Chongqing": Words("Beijing", "北京时间", "北京時間"),
        "Asia/Harbin": Words("Beijing", "北京时间", "北京時間"),
        "PRC": Words("Beijing", "北京时间", "北京時間"),
        "Asia/Hong_Kong": Words("Hong Kong", "香港时间", "香港時間"),
        "Asia/Taipei": Words("Taipei", "台北时间", "台北時間"),
        "Asia/Singapore": Words("Singapore", "新加坡时间", "新加坡時間"),
        "Asia/Tokyo": Words("Tokyo", "东京时间", "東京時間"),
        "Asia/Seoul": Words("Seoul", "首尔时间", "首爾時間"),
        "Asia/Kolkata": Words("India", "印度时间", "印度時間"),
        "Asia/Calcutta": Words("India", "印度时间", "印度時間"),
        "Australia/Sydney": Words("Sydney", "悉尼时间", "雪梨時間"),
        "Europe/London": Words("London", "伦敦时间", "倫敦時間"),
        "Europe/Paris": Words("Paris", "巴黎时间", "巴黎時間"),
        "Europe/Berlin": Words("Berlin", "柏林时间", "柏林時間"),
        "America/New_York": Words("New York", "美东时间", "美東時間"),
        "America/Chicago": Words("Chicago", "美中时间", "美中時間"),
        "America/Denver": Words("Denver", "丹佛时间", "丹佛時間"),
        "America/Los_Angeles": Words("Los Angeles", "美西时间", "美西時間"),
        "America/Vancouver": Words("Vancouver", "温哥华时间", "溫哥華時間"),
        "America/Toronto": Words("Toronto", "多伦多时间", "多倫多時間"),
        "GMT": Words("GMT", "格林威治时间", "格林威治時間"),
        "UTC": Words("UTC", "UTC 时间", "UTC 時間"),
    ]

    static func cityName(_ zone: TimeZone, _ wording: Wording) -> String {
        if let words = cityNames[zone.identifier] { return words[wording] }
        guard wording == .english else { return Words("", "本地时间", "本地時間")[wording] }
        guard zone.identifier.contains("/"), let city = zone.identifier.split(separator: "/").last else { return "your time zone" }
        return city.replacingOccurrences(of: "_", with: " ")
    }
}
