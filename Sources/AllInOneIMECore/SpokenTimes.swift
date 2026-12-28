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
    var hourWord: String

    static let hours = ["早上": 9, "午前": 9, "中午": 12, "下午": 15, "傍晚": 18, "晚上": 18]

    static let todaysParts: Set<String> = ["今夜", "今晩", "今朝", "오늘밤"]

    func number(_ text: String) -> Int? {
        if text.count == 4, let year = Int(text.compactMap { ReminderParser.chineseNumber(String($0)) }.map(String.init).joined()),
            year > 999
        {
            return year
        }
        return Int(text) ?? numbers[text] ?? Self.koreanNumber(text) ?? ReminderParser.chineseNumber(text)
    }

    private static func koreanNumber(_ text: String) -> Int? {
        let digits = Array("일이삼사오육칠팔구"), parts = text.split(separator: "십", omittingEmptySubsequences: false).map(String.init)
        func digit(_ part: String) -> Int? { part.count == 1 ? part.first.flatMap(digits.firstIndex).map { $0 + 1 } : nil }
        guard parts.count == 2 else { return digit(text) }
        guard let tens = parts[0].isEmpty ? 1 : digit(parts[0]), let ones = parts[1].isEmpty ? 0 : digit(parts[1]) else { return nil }
        return 10 * tens + ones
    }

    func part(_ written: String) -> String? {
        let written = written.filter { !$0.isWhitespace && $0 != "." }.uppercased()
        return parts[written] ?? parts[String(written.drop { $0 == "お" })]
    }

    static let slashDate =
        "(?<![0-9/.])(?:(?<slashyear>[0-9]{4})[/-]|(?<slashname>再来年|来年|今年|내후년|내년|올해)の?\\s*)?(?<slashmonth>[0-9]{1,2})(?:/|(?<=[0-9]{4}-[0-9]{1,2})-)(?<slashday>[0-9]{1,2})(?![0-9/]|\\s*(?:분기|半期))"
    static let halfOfDay = "[ap]\\.?m\\.?(?![a-z]|[0-9](?![0-9]?/[0-9])|들|님|씨|さん)"
    static let to = "[〜～~\\-–—]"
    private static let partsBeforeHours = "午前|午後|朝|昼|夕方|夜|深夜|夜中|오전|오후|아침|점심|저녁|밤|새벽|낮|[AP]\\.?M\\.?"
    static let digitClock =
        "(?<![0-9:/.])(?<h>[0-9]{1,2}):(?<m>[0-9]{2})(?![0-9:])(?:\\s*(?<after>\(halfOfDay)))?"
        + "|(?<![0-9:/.])(?<h12>[0-9]{1,2})\\s*(?<after12>\(halfOfDay))"
        + "|(?<![0-9:/.\\-])(?<bare>[0-9]{1,2})(?=\\s*\(to)\\s*(?:(?:\(partsBeforeHours))の?\\s*)?[0-9]{1,2}(?::[0-9]{2})?\\s*(?:時(?!間)|시(?!간)|\(halfOfDay)))"
    static let clockGroups = [
        "part", "hour", "native", "half", "minute", "before", "afterhour", "h", "m", "after", "h12", "after12", "bare", "tail", "noon",
        "alone",
    ]
}

extension SpokenTimes {
    private static let japaneseEnd =
        "(?:前後に|前後|までには|までに|までの|まで|前までに|頃に|頃|ごろに|ごろ|以降に|以降|からの|から|には|に(?![んぎほわ])|の(?![りびど])|は(?=[\\s\\p{Han}\\p{Katakana}]))?"

    static let japanese: SpokenTimes = {
        let n = "(?:[0-9]{1,2}|[〇零一二三四五六七八九十]{1,3})", start = "(?<![0-9〇零一二三四五六七八九十第])(?<![0-9]\\.)"
        let part = "午前|午後|早朝|明け方|未明|今朝|朝|お?昼|夕方|今夜|今晩|夜中|深夜|(?<!平安|昨)夜|晩|[AP]\\.?M\\.?"
        let hour = "時(?![間代点期給差短限計刻報停的預帰])", half = "半(?![分数導期額年日])"
        let until =
            "(?:(?:\(part))の?)?\\s*(?:正午|\(n)\\s*\(hour)(?:\\s*\(half)|\\s*\(n)\\s*分(?!後))?(?:\\s*\(halfOfDay))?|[0-9]{1,2}:[0-9]{2}(?:\\s*\(halfOfDay))?|[0-9]{1,2}\\s*\(halfOfDay)|(?<=午前|午後|朝|昼|夕方|夜|晩|[ap]m|[ap]m )[0-9]{1,2}(?![0-9:月日])|[0-9]{1,2}(?=まで))"
        let tail = "\\s*(?:から|\(to))\\s*(?<tail>\(until))"
        let end = japaneseEnd, kanji = "[〇零一二三四五六七八九十]{1,3}"
        let clockHour =
            "\(start)[0-9]{1,2}|(?<=午前|午後|朝|昼|夕方|夜|晩|の|[ap]m|[ap]m )\(kanji)|\(start)\(kanji)(?=時(?:[\\s半にのまかは、ご頃以ap〜～~\\-–—0-9〇零一二三四五六七八九十]|$))"
        return SpokenTimes(
            letters: ReminderPattern("[\\p{Han}\\p{Hiragana}\\p{Katakana}]", groups: []),
            durations: ReminderPattern(
                start
                    + "(?:(?:(?<days>\(n))日(?:間)?と?\\s*)?(?:(?<hours>\(n))\\s*時間と?\\s*)?(?<n>[0-9]{1,4}(?:\\.[0-9]+)?|[一二三四五六七八九十]{1,3})\\s*(?<unit>分|時間|日|週間|[かカヶケヵ箇個]月)"
                    + "(?<plus>半)?|(?<half>半)(?<unit2>時間|日))後(?:に(?!ん)|の|(?=[^ろ]|$))",
                groups: ["days", "hours", "n", "unit", "plus", "half", "unit2"]),
            dates: japaneseDates(n, start: start, end: end),
            clocks: ReminderPattern(
                "(?:(?<part>\(part))(?:の|には|に|は|ごとに?)?[、,]?\\s*)?(?:(?<hour>\(clockHour))\\s*\(hour)(?:\\s*(?<half>\(half))|\\s*(?<minute>\(n))\\s*分(?!後)(?<before>前(?!後))?)?(?:\\s*(?<afterhour>\(halfOfDay)))?"
                    + "|\(digitClock)|(?<noon>正午))(?:\(tail))?" + end + "|(?<alone>今夜|今晩|今朝)" + end,
                groups: clockGroups.filter { $0 != "native" }),
            attached: ReminderPattern(
                "^\\s*(?<alone>朝|お?昼|夕方|夜|晩|午前中|午前|午後)(?=[\\sにのまか、]|$)" + end, groups: ["alone"]),
            repeats: ReminderPattern(
                "週末ごと|毎(?:週|日(?!新聞)|月|年|朝|晩|夜|[火水木金土])|隔(?:週|日|月)|[間日週月年曜分時朝晩](?:ごと|おき)", groups: []),
            weekdays: Array("月火水木金土日"),
            days: [
                "今日": 0, "本日": 0, "きょう": 0, "明日": 1, "明": 1, "あした": 1, "あす": 1, "明後日": 2, "あさって": 2, "明々後日": 3, "明明後日": 3, "しあさって": 3,
            ],
            weeks: ["先々週": -2, "先週": -1, "今週": 0, "来週": 1, "再来週": 2, "さ来週": 2, "今週末": 0, "週末": 0, "来週末": 1],
            months: ["先月": -1, "今月": 0, "来月": 1, "再来月": 2],
            parts: [
                "午前": "午前", "午前中": "午前", "AM": "午前", "午後": "下午", "PM": "下午", "早朝": "早上", "明け方": "凌晨", "未明": "凌晨", "今朝": "早上",
                "朝": "早上", "昼": "中午", "夕方": "傍晚", "今夜": "晚上", "今晩": "晚上", "夜": "晚上", "晩": "晚上", "夜中": "半夜", "深夜": "半夜",
            ],
            units: ["分": .minute, "時間": .hour, "日": .day, "週間": .week], numbers: [:], hourWord: "時")
    }()

    private static func japaneseDates(_ n: String, start: String, end: String) -> ReminderPattern {
        let weekday = "(?:[(（][月火水木金土日](?:曜日?)?(?:[・･]?祝)?[)）]|[月火水木金土日]曜日?)", alone = "(?<![\\p{Hiragana}&&[^とでにはをがもへのらる]])",
            stops = "(?=[\\s、の0-9は]|に|ま|から|\\p{Han}|$)"
        return ReminderPattern(
            "(?:" + japaneseRepeatingDays + "|" + start
                + "(?:(?<year>[0-9]{4}|[〇零一二三四五六七八九]{4})年|令和(?<era>\(n))年|(?<yearname>再来年|来年|今年)の?)?\\s*(?<month>\(n))\\s*月\\s*(?<day>\(n))\\s*日(?![間目])"
                + "|(?<which>先月|今月|再来月|来月)の?\\s*(?<mday>\(n))\\s*日(?![間目])"
                + "|(?<name>明々後日|明明後日|明後日|明日(?![香葉菜美])|明(?=[晩朝](?:[\\s0-9にのまか]|$))|今日(?!子)|本日|(?:しあさって|あさって|あした|\(alone)(?:あす|きょう))\(stops))"
                + "|(?:(?<week>先々週|先週|再来週|さ来週|来週|今週)の?\\s*|(?<next>次の|今度の))?(?<weekday>[月火水木金土日])曜日?(?!大工|劇場|版|ロード)"
                + "|(?<endweek>来週末|今週末|週末)"
                + "|(?<only>(?<=(?:毎月|隔月)の?\\s{0,2})\(n)(?=\\s*日(?![間目]))|(?<![0-9])[0-9]{1,2}(?=日(?:に(?!分)|まで|の|から|\\s*(?:午前|午後|朝|昼|夕方|夜|[0-9]{1,2}(?:時|:)))))\\s*日"
                + "|" + slashDate + ")(?:\\s*\(weekday))?(?:中に|中(?=\\s|$))?" + end,
            groups: [
                "year", "era", "yearname", "month", "day", "which", "mday", "name", "week", "next", "weekday", "endweek", "only",
                "slashyear", "slashname",
                "slashmonth",
                "slashday",
            ] + repeatingDayGroups)
    }

    private static let native = "열두|열한|다섯|여섯|일곱|여덟|아홉|한|두|세|네|열"
    private static let koreanEnd = "(?:마다는|마다|까지는|까지|부터는|부터|에는|에|의|쯤에|쯤|경에|경|전까지|은|는)?"

    static let korean: SpokenTimes = {
        let n = "[0-9]{1,2}", start = "(?<![0-9])(?<![0-9]\\.)", word = "(?<![가-힣])",
            sino = "(?<![일이삼사오육칠팔구십백천])(?:[일이삼사오육칠팔구]?십[일이삼사오육칠팔구]?|[일이삼사오육칠팔구])",
            stop = "시(?!간|즌|리즈|나리오|험|작|선)"
        let part = "오전|오후|아침|점심|저녁|오늘\\s*밤|밤|새벽|낮|[AP]\\.?M\\.?"
        let hour = "(?:\(start)(?:\(n))|(?:\(native)))\\s*\(stop)"
        let until =
            "(?:(?:\(part))\\s*)?(?:정오|자정|\(hour)(?:\\s*반|\\s*(?:\(n)|\(sino))\\s*분)?(?:\\s*\(halfOfDay))?|\(n):[0-9]{2}(?:\\s*\(halfOfDay))?|\(n)\\s*\(halfOfDay)|(?<=오전|오후|아침|점심|저녁|밤|새벽|낮|[ap]m|[전후침심녁밤벽낮m] )\(n)(?![0-9:월일])|\(n)(?=까지))"
        let tail = "\\s*(?:부터|에서|\(to))\\s*(?<tail>\(until))"
        return SpokenTimes(
            letters: ReminderPattern("[가-힣]", groups: []),
            durations: ReminderPattern(
                "(?:(?:(?:\(start)(?<days>\(n))\\s*일|\(word)(?<dayname>하루|이틀|사흘|나흘))(?:과|하고)?\\s*)?"
                    + "(?:(?:(?:\(start)(?<hours>\(n))|(?:\(word)|(?<=하루|이틀|사흘|나흘|과|고))(?<nativehours>\(native)))\\s*시간\\s*)?(?:\(start)(?<n>[0-9]{1,4}(?:\\.[0-9]+)?)|(?<sino>\(sino))(?=\\s*분))\\s*(?<unit>분|시간|일|주일|주|개월|달)"
                    + "|(?:\(word)|(?<=하루|이틀|사흘|나흘|과|고))(?<w>\(native)|일)\\s*(?<unit3>시간|주일|주|달))"
                    + "|\(word)(?<name>하루|이틀|사흘|나흘)|\(word)(?<half>반)\\s*(?<unit2>시간))(?:\\s*(?<plus>반))?\\s*(?:뒤|후|있다가)(?:에|부터|쯤에|쯤)?(?=[^가-힣]|$)",
                groups: ["days", "dayname", "hours", "nativehours", "n", "sino", "unit", "w", "unit3", "name", "half", "unit2", "plus"]),
            dates: koreanDates(n, start: start, word: word),
            clocks: ReminderPattern(
                "(?:(?<part>\(part))(?:마다|이면|에는|에|은|는)?[,]?\\s*)?(?:(?:\(start)(?<hour>\(n))|(?:(?<=[가-힣]{2}|일|\(partsBeforeHours))|\(word))(?<native>\(native)))\\s*\(stop)"
                    + "(?:\\s*(?<half>반)(?=[^가-힣]|$|[까부에의쯤경은는마])|\\s*(?!(?<=\\s)이분(?![에까부]))(?<minute>\(n)|\(sino))\\s*분(?!\\s*(?:뒤|후))(?:\\s*(?<before>전)(?=[^가-힣]|$|에|까지|부터|쯤|의))?)?(?:\\s*(?<afterhour>\(halfOfDay)))?"
                    + "|\(digitClock)|\(word)(?<noon>정오|자정))(?:\(tail))?" + koreanEnd
                    + "(?:(?=[^가-힣]|$|와|과|나|이랑|하고|회의|미팅|약속)|(?<=[ap]m|\\.m|m\\.))"
                    + "|\(word)(?<alone>오늘\\s*밤)" + koreanEnd + "(?=[^가-힣]|$)",
                groups: clockGroups),
            attached: ReminderPattern("^\\s*(?<alone>오전|오후|아침|점심|저녁|밤)" + koreanEnd + "(?=\\s|$)", groups: ["alone"]),
            repeats: koreanRepeats(word: word, parts: partsBeforeHours, native: native),
            weekdays: Array("월화수목금토일"),
            days: ["오늘": 0, "내일": 1, "모레": 2, "내일모레": 2, "글피": 3],
            weeks: ["지지난": -2, "지난": -1, "저번": -1, "이번": 0, "다음": 1, "다다음": 2],
            months: ["지난": -1, "저번": -1, "이번": 0, "다음": 1, "내": 1, "다다음": 2],
            parts: [
                "오전": "午前", "AM": "午前", "오후": "下午", "PM": "下午", "아침": "早上", "점심": "中午", "낮": "中午", "저녁": "晚上", "밤": "晚上",
                "오늘밤": "晚上", "새벽": "凌晨",
            ],
            units: ["분": .minute, "시간": .hour, "일": .day, "주": .week, "주일": .week, "개월": .month, "달": .month],
            numbers: [
                "한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9, "열": 10, "열한": 11, "열두": 12, "일": 1,
                "하루": 1, "이틀": 2, "사흘": 3, "나흘": 4,
            ], hourWord: "시")
    }()

    private static func koreanDates(_ n: String, start: String, word: String) -> ReminderPattern {
        let parts = "오전|오후|아침|점심|저녁|밤|새벽|낮", after = "(?=[^가-힣]|$|마다|[과와]\\s|\(parts)|정오|자정|(?:\(native))\\s*시)"
        return ReminderPattern(
            "(?:" + koreanRepeatingDays(parts: parts, native: native)
                + "|\(start)(?:(?:(?<year>[0-9]{4})\\s*년|(?<yearname>내후년|내년|올해))\\s*)?(?<month>\(n))\\s*월\\s*(?<day>\(n))\\s*일(?!간|차|째|생|자)"
                + "|(?:\(word)(?<which>다다음|다음|이번|지난|저번|내(?=달))\\s*달\\s*)(?<mday>\(n))\\s*일(?!간|차|째)"
                + "|\(word)(?<name>내일\\s?모레|글피|모레|내일|오늘(?!\\s*밤(?:\(koreanEnd)(?:[^가-힣]|$)|(?:\(native))\\s*시)))"
                + "|(?:\(word)|(?<=매주|격주))(?:(?<week>다다음|다음|이번|지지난|지난|저번)\\s*(?:주\\s*)?)?(?<weekday>[월화수목금토일])요일"
                + "|\(word)(?:(?<endweek>다음|이번|지난|저번)\\s*주?\\s*)?주말"
                + "|\(start)(?<only>\(n))일(?:(?<=(?:매달|매월|격월|달마다)\\s{0,2}[0-9]{1,2}일)(?!간|차|째)|(?=에|까지|부터|의|\\s*(?:\(parts)|\(n)(?:시|:))))"
                + "|" + slashDate + ")(?:\\s*(?:[(（][월화수목금토일](?:요일)?[)）]|[월화수목금토일]요일))?" + koreanEnd + "(?:" + after
                + "|(?<=월\\s{0,2}[0-9]{1,2}\\s{0,2}일))",
            groups: [
                "year", "yearname", "month", "day", "which", "mday", "name", "week", "weekday", "endweek", "only", "slashyear", "slashname",
                "slashmonth",
                "slashday",
            ] + repeatingDayGroups)
    }
}
