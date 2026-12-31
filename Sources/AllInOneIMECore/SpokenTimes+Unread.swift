import Foundation

extension SpokenTimes {
    struct Unread: Sendable {
        var dates: ReminderPattern
        var starts: ReminderPattern
        var periods: ReminderPattern
    }

    static let impossibleSlash = "(?<![0-9/.])(?:0?2/(?:29|30|31)|(?:0?[469]|11)/31)(?![0-9/])"

    static let unreadKorean: Unread = {
        let number = "[0-9]{1,2}\\s*", day = "일(?!간|차|째|생|자)", noun = "(?<![가-힣])"
        let ahead = "\(noun)(?:다음\\s*다음|다다음|다음)\\s*(?:주|달|해)|\(noun)(?:[내차]주|내달|익월|내후년|내년|명년|새해)"
        let season = "봄|여름|가을|겨울|상반기|하반기", part = "(?:\\s*(?:초순|초|중순|중반|중|하순|말|\(season)|[0-9]분기|학기|(?:첫|둘|셋|넷)째\\s*주|[월화수목금토일](?=\\s)))"
        let other = "\(noun)이번\\s*(?:주|달|해)|\(noun)(?:금주|이달|올해|금년)|[0-9]{4}\\s*년|[연월]\\s*[초말]|\(noun)(?:(?:새|다음)\\s*학기|\(season))"
        let hours = "\(number)(?:시(?!간)|:|[ap]\\.?m)|(?:열두|열한|다섯|여섯|일곱|여덟|아홉|한|두|세|네|열)\\s*시(?!간)"
        let clock = "(?:(?:오전|오후|아침|점심|저녁|밤|새벽|낮)에?\\s*)?(?:\(hours))|정오|자정"
        let every = "매[일주달월년]|격[일주월]|날마다|평일\\s*(?:마다|매일)|이틀마다|사흘마다|\(number)(?:일|주)\\s*마다"
        return Unread(
            dates: ReminderPattern("\(number)월\\s*\(number)\(day)|달\\s*\(number)\(day)|" + impossibleSlash, groups: []),
            starts: ReminderPattern(
                "(?:\(ahead)|\(other)|(?<![0-9])\(number)월)\(part)?\\s*부터\\s*,?\\s*(?=\(clock)|\(every)|[.!]?$)", groups: []),
            periods: ReminderPattern(
                "(?:\(ahead)|\(noun)[연월]\\s*[초말]|(?<![0-9])\(number)월)\(part)?(?:쯤|중)?(?:에는|에|의)?\\s*,?\\s*(?=\(clock)|\(every))|\\s\(ahead)[.!]?$",
                groups: []))
    }()

    static let unreadJapanese: Unread = {
        let number = "[0-9〇一二三四五六七八九十]{1,3}\\s*", early = "初め|始め|初旬|上旬|中旬|下旬|半ば|末"
        let ahead = "(?:再来|さ来|[来翌])[週月年]度?|週明け|新年度?"
        let part = "(?:の?(?:\(early)|頭|春|夏|秋|冬|第?\(number)週|上半期|下半期|[月火水木金土日](?=\\s)))"
        let other = "今[週月年]度?|[0-9]{4}年|年[明末始初]け?|月(?:初め|初|末)|上半期|下半期|(?<!\\p{Han})[春夏秋冬]"
        let clock = "(?:(?:午前|午後|早朝|朝|昼|夕方|夜|晩|深夜)の?\\s*)?(?:\(number)時(?!間)|[0-9]{1,2}(?::|\\s*[ap]\\.?m))|正午"
        let every = "毎[日週月年朝晩夕]|隔[日週月]|平日(?:ごと|は?毎)|\(number)(?:日|週間)(?:ごと|おき)"
        return Unread(
            dates: ReminderPattern(
                "\(number)月\\s*\(number)日(?![間目])|(?:再来|[今来翌])月の?\\s*\(number)日(?![間目])|" + impossibleSlash, groups: []),
            starts: ReminderPattern(
                "(?:\(ahead)|\(other)|\(number)月)\(part)?\\s*から\\s*、?\\s*(?=\(clock)|\(every)|[。!]?$)", groups: []),
            periods: ReminderPattern(
                "(?:\(ahead)|\(number)月)\(part)?(?:中|頃|ごろ|あたり)?(?:には|の|に|は)?\\s*、?\\s*(?=\(clock)|\(every))|\\s\(ahead)[。!]?$", groups: []))
    }()
}

extension ReminderParser {
    func startsVaguely(_ source: String, _ words: SpokenTimes, _ unread: SpokenTimes.Unread, now: Date) -> Bool {
        !unread.starts.all(in: source).isEmpty && !words.repeats.all(in: source).isEmpty && periodStart(in: source, words, now: now) == nil
            && !words.dates.all(in: source).contains { $0.ends(with: "부터는?|から", in: source) }
    }

    func leavesTimeOpen(_ text: String, _ source: String, _ unread: SpokenTimes.Unread, now: Date) -> Bool {
        if !unread.dates.all(in: source).isEmpty || !unread.starts.all(in: source).isEmpty { return true }
        guard !unread.periods.all(in: source).isEmpty else { return false }
        guard let day = written(text, now: now).due.flatMap(calendar.date) else { return true }
        let today = calendar.startOfDay(for: now)
        return (calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: day)).day ?? 0) <= 1
    }
}
