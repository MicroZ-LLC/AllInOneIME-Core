import Foundation

enum RewriteNames {
    private static let surnames =
        "王李张張刘劉陈陳杨楊黄黃赵趙吴吳周徐孙孫马馬朱胡郭何高林罗羅郑鄭梁谢謝宋唐许許韩韓冯馮邓鄧曹彭曾萧蕭肖田董袁潘蒋蔣蔡余杜叶葉程苏蘇魏吕呂丁任沈姚卢盧姜崔钟鍾谭譚陆陸汪范金石廖贾賈夏韦韋付傅方白邹鄒孟熊秦邱江尹薛阎閻段雷侯龙龍史陶黎贺賀顾顧毛郝龚龔邵万钱錢严嚴覃武戴莫孔向汤湯"
    private static let titled = rewritePattern(
        "(?<![本上下每两這这那])[\(surnames)](?:总监|经理|老师|主任|先生|女士|小姐|医生|教授|局长|处长|科长|律师|阿姨|叔叔|部长|總監|經理|老師"
            + "|总(?![结计共数体量额之是])|總(?![結計共數體量額之是])|工(?![作程资具地厂人业])|董|哥|姐)")
    private static let familiar = rewritePattern("(?<![大幼])[小老][\(surnames.filter { !"时方白石金高".contains($0) })](?![心时車车组組])")
    private static let given = rewritePattern(
        "(?<=[给給找跟和叫让讓问問约約@])[\(surnames.filter { !"向任方高白金石马万".contains($0) })]"
            + "(?:(?![说說的了吧吗呢一下个也都要会去来在发打看听讲聊谈问答送带做把帮和跟给让叫找约是有没不就再还先后等们自他她我你这那来过对])[\\p{Han}]){1,2}")
    private static let latin = rewritePattern("(?<![A-Za-z])[A-Z][a-z]{2,}(?![A-Za-z]|['’][Tt](?![A-Za-z]))")

    private static let firstNames: Set<String> = [
        "adam", "alex", "alice", "amy", "andrew", "anna", "ben", "bob", "brian", "carol", "charles", "chris", "daniel", "david", "emily",
        "emma", "eric", "george", "helen", "henry", "jack", "james", "jane", "jason", "jennifer", "jerry", "jim", "john", "kate", "kevin",
        "laura", "leo", "linda", "lisa", "lucy", "maria", "mary", "michael", "mike", "nancy", "nick", "paul", "peter", "robert", "ryan",
        "sam", "sara", "sarah", "simon", "steve", "susan", "thomas", "tim", "tom", "tony",
    ]
    private static let casual: Set<String> = [
        "gonna", "wanna", "gotta", "lemme", "gimme", "dunno", "kinda", "sorta", "outta", "gotcha", "yeah", "yep", "nope", "cuz", "coz",
        "thx", "pls", "plz", "tmr", "tmrw", "info", "docs", "mtg", "appt", "msg", "approx", "dept", "mgr", "fyi", "asap", "btw",
        "repo", "config",
    ]
    private static let calendar: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march", "april", "may",
        "june", "july", "august", "september", "october", "november", "december", "mon", "tue", "tues", "wed", "thu", "thur", "thurs",
        "fri", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]

    static func values(in text: RewriteText) -> [RewriteValue] {
        var out = [titled, familiar, given].compactMap { $0 }.flatMap { text.matches($0) }.map { value($0.range, latin: false, text) }
        out += (latin.map { text.matches($0) } ?? []).compactMap { match in
            guard let word = match.groups[0]?.lowercased(), !calendar.contains(word), !casual.contains(word) else { return nil }
            let known = firstNames.contains(word), unknown = !RedactionWords.isEnglish(word)
            let starts = startsSentence(match.range.lowerBound, in: text.masked)
            if known || unknown && !starts { return value(match.range, latin: true, text) }
            guard unknown || !starts else { return nil }
            var guess = value(match.range, latin: true, text)
            guess.isGuess = true
            return guess
        }
        return out
    }

    private static func value(_ range: Range<Int>, latin: Bool, _ text: RewriteText) -> RewriteValue {
        let written = text.written(range)
        return RewriteValue(kind: .name, meaning: .name(written, latin: latin), written: written, range: range)
    }

    private static func startsSentence(_ index: Int, in text: [Character]) -> Bool {
        guard let before = text[..<index].last(where: { !" \t\"'“‘(-*•".contains($0) }) else { return true }
        return ".!?。！？:：\n".contains(before) || before.isNewline
    }
}
