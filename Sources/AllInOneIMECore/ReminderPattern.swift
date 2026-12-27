import Foundation

struct ReminderPattern: Sendable {
    struct Found {
        let range: Range<String.Index>
        let groups: [String: String]

        subscript(name: String) -> String? { groups[name] }
    }

    private let regex: NSRegularExpression?
    private let names: [String]

    init(_ pattern: String, groups names: [String]) {
        regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        self.names = names
    }

    func all(in text: String) -> [Found] {
        guard let regex else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            var groups: [String: String] = [:]
            for name in names {
                if let written = Range(match.range(withName: name), in: text) { groups[name] = String(text[written]) }
            }
            return Found(range: range, groups: groups)
        }
    }
}

struct SpokenTimes: Sendable {
    var says: @Sendable (String) -> Bool
    var durations: ReminderPattern
    var dates: ReminderPattern
    var clocks: ReminderPattern
    var repeats: ReminderPattern
    var particles: String
    var weekdays: [Character]
    var days: [String: Int]
    var weeks: [String: Int]
    var parts: [String: String]
    var units: [String: ReminderParser.Duration.Unit]
    var numbers: [String: Int]

    func number(_ text: String) -> Int? { Int(text) ?? numbers[text] ?? ReminderParser.chineseNumber(text) }
}

extension SpokenTimes {
    static let japanese: SpokenTimes = {
        let n = "(?:[0-9]{1,2}|[〇零一二三四五六七八九十]{1,3})", start = "(?<![0-9〇零一二三四五六七八九十第])"
        let part = "午前|午後|早朝|明け方|未明|今朝|朝|昼|夕方|今夜|今晩|夜中|深夜|夜|晩|AM|PM"
        let hour = "時(?!間|代|点|期|給|差|短|限|計|刻|報)", half = "半(?!分|数|導|期|額|年|日)"
        let tail = "\\s*(?:から|[〜～~\\-–])\\s*(?:(?:\(part))の?)?\\s*(?:\(n)\(hour)(?:\(half)|\(n)分)?|[0-9]{1,2}:[0-9]{2})"
        let particles = "(?:までに|まで|前までに|前に|前(?=\\s|$)|頃に|頃|ごろに|ごろ|以降に|以降|から|に|の|は(?=[\\s\\p{Han}\\p{Katakana}]))?"
        let weekday = "[(（][月火水木金土日](?:曜日?)?(?:[・･]?祝)?[)）]"
        return SpokenTimes(
            says: saysJapanese,
            durations: ReminderPattern(
                start + "(?:(?<n>[0-9]{1,4}|[一二三四五六七八九十]{1,3})\\s*(?<unit>分|時間|日|週間|[かカヶケヵ箇個]月)(?<plus>半)?|(?<half>半)(?<unit2>時間|日))後"
                    + "(?:に|の|(?=[^ろ]|$))", groups: ["n", "unit", "plus", "half", "unit2"]),
            dates: ReminderPattern(
                "(?:" + start + "(?:(?<year>[0-9]{4})年|令和(?<era>\(n))年)?\\s*(?<month>\(n))\\s*月\\s*(?<day>\(n))\\s*日(?!間|目)"
                    + "|(?<which>来|今)月の?\\s*(?<mday>\(n))\\s*日(?!間|目)"
                    + "|(?<name>明々後日|明明後日|しあさって|明後日|あさって|明日(?!香|葉|菜|美)|あした|(?<![\\p{Hiragana}])あす(?=[\\s0-9の\\p{Han}])|今日(?!子)|きょう(?!だい))"
                    + "|(?:(?<week>再来週|さ来週|来週|今週)の?\\s*|(?<next>次の|今度の))?(?<weekday>[月火水木金土日])曜日?(?!大工|劇場|版|ロード)"
                    + "|(?<endweek>来週末|今週末|週末)"
                    + "|\(start)(?<only>\(n))\\s*日(?![間目本程付報常数々後])"
                    + ")(?:\\s*\(weekday))?(?:中に|中(?=\\s|$))?" + particles,
                groups: ["year", "era", "month", "day", "which", "mday", "name", "week", "next", "weekday", "endweek", "only"]),
            clocks: ReminderPattern(
                "(?:(?<part>\(part))の?\\s*)?(?:\(start)(?<hour>\(n))\\s*\(hour)(?:\\s*(?<half>\(half))|\\s*(?<minute>\(n))\\s*分(?!後))?"
                    + "|(?<![0-9:/])(?<h>[0-9]{1,2}):(?<m>[0-9]{2})(?![0-9:])|(?<noon>正午))(?:\(tail))?" + particles
                    + "|(?<alone>今夜|今晩|今朝)" + particles,
                groups: ["part", "hour", "half", "minute", "h", "m", "noon", "alone"]),
            repeats: ReminderPattern("毎(?:週|日|月|年|朝|晩|夜)", groups: []),
            particles: "のにはと、,",
            weekdays: Array("月火水木金土日"),
            days: ["今日": 0, "きょう": 0, "明日": 1, "あした": 1, "あす": 1, "明後日": 2, "あさって": 2, "明々後日": 3, "明明後日": 3, "しあさって": 3],
            weeks: ["今週": 0, "来週": 1, "再来週": 2, "さ来週": 2, "今週末": 0, "週末": 0, "来週末": 1],
            parts: [
                "午前": "午前", "AM": "午前", "午後": "下午", "PM": "下午", "早朝": "早上", "明け方": "凌晨", "未明": "凌晨", "今朝": "早上", "朝": "早上",
                "昼": "中午", "夕方": "傍晚", "今夜": "晚上", "今晩": "晚上", "夜": "晚上", "晩": "晚上", "夜中": "凌晨", "深夜": "凌晨",
            ],
            units: ["分": .minute, "時間": .hour, "日": .day, "週間": .week], numbers: [:])
    }()

    private static func saysJapanese(_ text: String) -> Bool {
        if Language.isJapanese(text) { return true }
        if text.range(of: "曜|午前|明後日|再来週|来週|時半|時間後|週間後|令和|今晩|[(（][月火水木金土][)）]", options: .regularExpression) != nil { return true }
        return text.range(of: "[0-9〇一二三四五六七八九十]\\s*時", options: .regularExpression) != nil
            && text.range(of: "[天點点號号週周個个的會这這们們了吗嗎]|[上下中][午]|[早晚]上|凌晨|傍晚|[礼禮]拜|星期", options: .regularExpression) == nil
    }

    static let korean: SpokenTimes = {
        let native = "열두|열한|다섯|여섯|일곱|여덟|아홉|한|두|세|네|열"
        let n = "[0-9]{1,2}", start = "(?<![0-9])", word = "(?<![가-힣])"
        let part = "오전|오후|아침|점심|저녁|오늘\\s*밤|밤|새벽|낮|AM|PM"
        let particles = "(?:까지는|까지|부터|에는|에|의|쯤에|쯤|경에|경|전까지|은|는)?"
        let ends = "(?=[^가-힣]|$|(?:오전|오후|아침|저녁|밤|새벽|낮|정오|자정)|(?:\(native))\\s*시)"
        let hour = "(?:\(start)(?:\(n))|(?:\(native)))\\s*시(?!간|즌|리즈|험|작|선)"
        let tail = "\\s*(?:부터|에서|[〜～~\\-–])\\s*(?:(?:\(part))\\s*)?(?:\(hour)(?:\\s*반|\\s*\(n)\\s*분)?|\(n):[0-9]{2})"
        return SpokenTimes(
            says: { $0.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } },
            durations: ReminderPattern(
                "(?:\(start)(?<n>[0-9]{1,4})\\s*(?<unit>분|시간|일|주일|주|개월|달)|\(word)(?<w>\(native)|일)\\s*(?<unit3>시간|주일|주|달)"
                    + "|\(word)(?<name>하루|이틀|사흘|나흘))(?:\\s*(?<plus>반))?\\s*(?:뒤|후|있다가)(?:에|쯤에|쯤)?(?=[^가-힣]|$)",
                groups: ["n", "unit", "w", "unit3", "name", "plus"]),
            dates: ReminderPattern(
                "(?:\(start)(?:(?<year>[0-9]{4})\\s*년\\s*)?(?<month>\(n))\\s*월\\s*(?<day>\(n))\\s*일(?!간|차|째)"
                    + "|(?:\(word)(?<which>다음|이번)\\s*달\\s*)(?<mday>\(n))\\s*일(?!간|차|째)"
                    + "|\(word)(?<name>내일모레|내일\\s모레|글피|모레|내일|오늘(?!\\s*밤))"
                    + "|\(word)(?:(?<week>다다음|다음|이번)\\s*주\\s*)?(?<weekday>[월화수목금토일])요일"
                    + "|\(word)(?:(?<endweek>다음|이번)\\s*주?\\s*)?주말"
                    + "|\(start)(?<only>\(n))일(?!간|차|째|\\s*(?:뒤|후))"
                    + ")(?:\\s*[(（][월화수목금토일](?:요일)?[)）])?" + particles + ends,
                groups: ["year", "month", "day", "which", "mday", "name", "week", "weekday", "endweek", "only"]),
            clocks: ReminderPattern(
                "(?:\(word)(?<part>\(part))\\s*)?(?:(?:\(start)(?<hour>\(n))|(?:(?<=[가-힣]{2})|\(word))(?<native>\(native)))\\s*시(?!간|즌|리즈|험|작|선)"
                    + "(?:\\s*(?<half>반)(?![가-힣&&[^까부에의쯤경은는]])|\\s*(?<minute>\(n))\\s*분(?!\\s*(?:뒤|후)))?"
                    + "|(?<![0-9:/])(?<h>\(n)):(?<m>[0-9]{2})(?![0-9:])|\(word)(?<noon>정오|자정))(?:\(tail))?" + particles + "(?=[^가-힣]|$)"
                    + "|\(word)(?<alone>오늘\\s*밤)" + particles + "(?=[^가-힣]|$)",
                groups: ["part", "hour", "native", "half", "minute", "h", "m", "noon", "alone"]),
            repeats: ReminderPattern("\(word)매(?:주|일|달|월|년)|마다", groups: []),
            particles: "",
            weekdays: Array("월화수목금토일"),
            days: ["오늘": 0, "내일": 1, "모레": 2, "내일모레": 2, "글피": 3],
            weeks: ["이번": 0, "다음": 1, "다다음": 2],
            parts: [
                "오전": "午前", "AM": "午前", "오후": "下午", "PM": "下午", "아침": "早上", "점심": "中午", "낮": "中午", "저녁": "晚上", "밤": "晚上",
                "오늘밤": "晚上", "새벽": "凌晨",
            ],
            units: ["분": .minute, "시간": .hour, "일": .day, "주": .week, "주일": .week, "개월": .month, "달": .month],
            numbers: [
                "한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9, "열": 10, "열한": 11, "열두": 12, "일": 1,
                "하루": 1, "이틀": 2, "사흘": 3, "나흘": 4,
            ])
    }()
}
