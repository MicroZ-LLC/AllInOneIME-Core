import Foundation

struct SpokenTimes: Sendable {
    var letters: ReminderPattern
    var durations: ReminderPattern
    var dates: ReminderPattern
    var clocks: ReminderPattern
    var attached: ReminderPattern
    var repeats: ReminderPattern
    var weekdays: [Character]
    var days: [String: Int]
    var weeks: [String: Int]
    var months: [String: Int]
    var parts: [String: String]
    var units: [String: ReminderParser.Duration.Unit]
    var numbers: [String: Int]

    static let hours = ["早上": 9, "午前": 9, "中午": 12, "下午": 15, "傍晚": 18, "晚上": 18]

    static let todaysParts: Set<String> = ["今夜", "今晩", "今朝", "오늘밤"]

    func number(_ text: String) -> Int? {
        if text.count == 4, let year = Int(text.compactMap { ReminderParser.chineseNumber(String($0)) }.map(String.init).joined()),
            year > 999
        {
            return year
        }
        return Int(text) ?? numbers[text] ?? ReminderParser.chineseNumber(text)
    }

    func part(_ written: String) -> String? {
        let written = written.filter { !$0.isWhitespace && $0 != "." }.uppercased()
        return parts[written] ?? parts[String(written.drop { $0 == "お" })]
    }

    static let slashDate =
        "(?<![0-9/.])(?:(?<slashyear>[0-9]{4})[/-])?(?<slashmonth>[0-9]{1,2})(?:/|(?<=[0-9]{4}-[0-9]{1,2})-)(?<slashday>[0-9]{1,2})(?![0-9/])"
    static let digitClock =
        "(?<![0-9:/.])(?<h>[0-9]{1,2}):(?<m>[0-9]{2})(?![0-9:])(?:\\s*(?<after>[ap]\\.?m\\.?)(?![a-z0-9]))?"
        + "|(?<![0-9:/.])(?<h12>[0-9]{1,2})\\s*(?<after12>[ap]\\.?m\\.?)(?![a-z0-9])"
}

extension SpokenTimes {
    private static let japaneseEnd =
        "(?:前後に|前後|までに|まで|前までに|頃に|頃|ごろに|ごろ|以降に|以降|から|に(?![んぎほわ])|の(?![りびど])|は(?=[\\s\\p{Han}\\p{Katakana}]))?"

    static let japanese: SpokenTimes = {
        let n = "(?:[0-9]{1,2}|[〇零一二三四五六七八九十]{1,3})", start = "(?<![0-9〇零一二三四五六七八九十第])"
        let part = "午前|午後|早朝|明け方|未明|今朝|朝|お?昼|夕方|今夜|今晩|夜中|深夜|(?<!平安|昨)夜|晩|[AP]M"
        let hour = "時(?![間代点期給差短限計刻報停的預帰])", half = "半(?![分数導期額年日])"
        let tail =
            "\\s*(?:から|[〜～~\\-–])\\s*(?:(?:\(part))の?)?\\s*(?:\(n)\(hour)(?:\(half)|\(n)分)?|[0-9]{1,2}:[0-9]{2}(?:\\s*(?<rangeafter>[ap]\\.?m\\.?)(?![a-z0-9]))?)"
        let end = japaneseEnd, kanji = "[〇零一二三四五六七八九十]{1,3}"
        let clockHour = "\(start)[0-9]{1,2}|(?<=午前|午後|朝|昼|夕方|夜|晩|の)\(kanji)|\(start)\(kanji)(?=時(?:[\\s半にのまかは、0-9〇零一二三四五六七八九十]|$))"
        return SpokenTimes(
            letters: ReminderPattern("[\\p{Han}\\p{Hiragana}\\p{Katakana}]", groups: []),
            durations: ReminderPattern(
                start + "(?:(?:(?<hours>\(n))\\s*時間\\s*)?(?<n>[0-9]{1,4}|[一二三四五六七八九十]{1,3})\\s*(?<unit>分|時間|日|週間|[かカヶケヵ箇個]月)"
                    + "(?<plus>半)?|(?<half>半)(?<unit2>時間|日))後(?:に(?!ん)|の|(?=[^ろ]|$))",
                groups: ["hours", "n", "unit", "plus", "half", "unit2"]),
            dates: japaneseDates(n, start: start, end: end),
            clocks: ReminderPattern(
                "(?:(?<part>\(part))の?\\s*)?(?:(?<hour>\(clockHour))\\s*\(hour)(?:\\s*(?<half>\(half))|\\s*(?<minute>\(n))\\s*分(?!後)(?<before>前(?!後))?)?"
                    + "|\(digitClock)|(?<noon>正午))(?:\(tail))?" + end + "|(?<alone>今夜|今晩|今朝)" + end,
                groups: ["part", "hour", "half", "minute", "before", "h", "m", "after", "h12", "after12", "rangeafter", "noon", "alone"]),
            attached: ReminderPattern(
                "^\\s*(?<alone>朝|お?昼|夕方|夜|晩|午前中|午前|午後)(?=[\\sにのまか、]|$)" + end, groups: ["alone"]),
            repeats: ReminderPattern("毎(?:週|日(?!新聞)|月|年|朝|晩|夜)", groups: []),
            weekdays: Array("月火水木金土日"),
            days: [
                "今日": 0, "本日": 0, "きょう": 0, "明日": 1, "明": 1, "あした": 1, "あす": 1, "明後日": 2, "あさって": 2, "明々後日": 3, "明明後日": 3, "しあさって": 3,
            ],
            weeks: ["先々週": -2, "先週": -1, "今週": 0, "来週": 1, "再来週": 2, "さ来週": 2, "今週末": 0, "週末": 0, "来週末": 1],
            months: ["先月": -1, "今月": 0, "来月": 1, "再来月": 2],
            parts: [
                "午前": "午前", "午前中": "午前", "AM": "午前", "午後": "下午", "PM": "下午", "早朝": "早上", "明け方": "凌晨", "未明": "凌晨", "今朝": "早上",
                "朝": "早上", "昼": "中午", "夕方": "傍晚", "今夜": "晚上", "今晩": "晚上", "夜": "晚上", "晩": "晚上", "夜中": "凌晨", "深夜": "凌晨",
            ],
            units: ["分": .minute, "時間": .hour, "日": .day, "週間": .week], numbers: [:])
    }()

    private static func japaneseDates(_ n: String, start: String, end: String) -> ReminderPattern {
        let weekday = "(?:[(（][月火水木金土日](?:曜日?)?(?:[・･]?祝)?[)）]|[月火水木金土日]曜日?)", alone = "(?<![\\p{Hiragana}])",
            stops = "(?=[\\s、の0-9は]|に|ま|\\p{Han}|$)"
        return ReminderPattern(
            "(?:" + start + "(?:(?<year>[0-9]{4}|[〇零一二三四五六七八九]{4})年|令和(?<era>\(n))年)?\\s*(?<month>\(n))\\s*月\\s*(?<day>\(n))\\s*日(?![間目])"
                + "|(?<which>先月|今月|再来月|来月)の?\\s*(?<mday>\(n))\\s*日(?![間目])"
                + "|(?<name>明々後日|明明後日|明後日|明日(?![香葉菜美])|明(?=[晩朝](?:[\\s0-9にのまか]|$))|今日(?!子)|本日|\(alone)(?:しあさって|あさって|あした|あす|きょう)\(stops))"
                + "|(?:(?<week>先々週|先週|再来週|さ来週|来週|今週)の?\\s*|(?<next>次の|今度の))?(?<weekday>[月火水木金土日])曜日?(?!大工|劇場|版|ロード)"
                + "|(?<endweek>来週末|今週末|週末)"
                + "|(?<![0-9])(?<only>[0-9]{1,2})日(?=に(?!分)|まで|の|から|\\s*(?:午前|午後|朝|昼|夕方|夜|[0-9]{1,2}(?:時|:)))"
                + "|" + slashDate + ")(?:\\s*\(weekday))?(?:中に|中(?=\\s|$))?" + end,
            groups: [
                "year", "era", "month", "day", "which", "mday", "name", "week", "next", "weekday", "endweek", "only", "slashyear",
                "slashmonth",
                "slashday",
            ])
    }

    private static let native = "열두|열한|다섯|여섯|일곱|여덟|아홉|한|두|세|네|열"
    private static let koreanEnd = "(?:까지는|까지|부터|에는|에|의|쯤에|쯤|경에|경|전까지|은|는)?"

    static let korean: SpokenTimes = {
        let n = "[0-9]{1,2}", start = "(?<![0-9])", word = "(?<![가-힣])", stop = "시(?!간|즌|리즈|나리오|험|작|선)"
        let part = "오전|오후|아침|점심|저녁|오늘\\s*밤|밤|새벽|낮|[AP]M"
        let hour = "(?:\(start)(?:\(n))|(?:\(native)))\\s*\(stop)"
        let tail =
            "\\s*(?:부터|에서|[〜～~\\-–])\\s*(?:(?:\(part))\\s*)?(?:\(hour)(?:\\s*반|\\s*\(n)\\s*분)?|\(n):[0-9]{2}(?:\\s*(?<rangeafter>[ap]\\.?m\\.?)(?![a-z0-9]))?)"
        return SpokenTimes(
            letters: ReminderPattern("[가-힣]", groups: []),
            durations: ReminderPattern(
                "(?:\(start)(?:(?<hours>\(n))\\s*시간\\s*)?(?<n>[0-9]{1,4})\\s*(?<unit>분|시간|일|주일|주|개월|달)|\(word)(?<w>\(native)|일)\\s*(?<unit3>시간|주일|주|달)"
                    + "|\(word)(?<name>하루|이틀|사흘|나흘))(?:\\s*(?<plus>반))?\\s*(?:뒤|후|있다가)(?:에|쯤에|쯤)?(?=[^가-힣]|$)",
                groups: ["hours", "n", "unit", "w", "unit3", "name", "plus"]),
            dates: koreanDates(n, start: start, word: word),
            clocks: ReminderPattern(
                "(?:(?<part>\(part))\\s*)?(?:(?:\(start)(?<hour>\(n))(?:\\s*[-~〜～]\\s*\(n)(?=\\s*시))?|(?:(?<=[가-힣]{2})|\(word))(?<native>\(native)))\\s*\(stop)"
                    + "(?:\\s*(?<half>반)(?=[^가-힣]|$|[까부에의쯤경은는])|\\s*(?<minute>\(n))\\s*분(?!\\s*(?:뒤|후))(?:\\s*(?<before>전)(?=[^가-힣]|$|에))?)?"
                    + "|\(digitClock)|\(word)(?<noon>정오|자정))(?:\(tail))?" + koreanEnd
                    + "(?:(?=[^가-힣]|$|와|과|나|이랑|하고|회의|미팅|약속)|(?<=[ap]m|\\.m|m\\.))"
                    + "|\(word)(?<alone>오늘\\s*밤)" + koreanEnd + "(?=[^가-힣]|$)",
                groups: [
                    "part", "hour", "native", "half", "minute", "before", "h", "m", "after", "h12", "after12", "rangeafter", "noon",
                    "alone",
                ]),
            attached: ReminderPattern("^\\s*(?<alone>오전|오후|아침|점심|저녁|밤)" + koreanEnd + "(?=\\s|$)", groups: ["alone"]),
            repeats: ReminderPattern("\(word)매(?:주|일|달|월|년)(?=[\\s0-9]|$)|(?:요일|날|주말)마다", groups: []),
            weekdays: Array("월화수목금토일"),
            days: ["오늘": 0, "내일": 1, "모레": 2, "내일모레": 2, "글피": 3],
            weeks: ["지지난": -2, "지난": -1, "저번": -1, "이번": 0, "다음": 1, "다다음": 2],
            months: ["지난": -1, "저번": -1, "이번": 0, "다음": 1, "다다음": 2],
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

    private static func koreanDates(_ n: String, start: String, word: String) -> ReminderPattern {
        let parts = "오전|오후|아침|점심|저녁|밤|새벽|낮", after = "(?=[^가-힣]|$|마다|\(parts)|정오|자정|(?:\(native))\\s*시)"
        return ReminderPattern(
            "(?:\(start)(?:(?<year>[0-9]{4})\\s*년\\s*)?(?<month>\(n))\\s*월\\s*(?<day>\(n))\\s*일(?!간|차|째)"
                + "|(?:\(word)(?<which>다다음|다음|이번|지난|저번)\\s*달\\s*)(?<mday>\(n))\\s*일(?!간|차|째)"
                + "|\(word)(?<name>내일\\s?모레|글피|모레|내일|오늘(?!\\s*밤))"
                + "|\(word)(?:(?<week>다다음|다음|이번|지지난|지난|저번)\\s*(?:주\\s*)?)?(?<weekday>[월화수목금토일])요일"
                + "|\(word)(?:(?<endweek>다음|이번|지난|저번)\\s*주?\\s*)?주말"
                + "|\(start)(?<only>\(n))일(?=에|까지|부터|의|\\s*(?:\(parts)|\(n)(?:시|:)))"
                + "|" + slashDate + ")(?:\\s*(?:[(（][월화수목금토일](?:요일)?[)）]|[월화수목금토일]요일))?" + koreanEnd + after,
            groups: [
                "year", "month", "day", "which", "mday", "name", "week", "weekday", "endweek", "only", "slashyear", "slashmonth",
                "slashday",
            ])
    }
}
