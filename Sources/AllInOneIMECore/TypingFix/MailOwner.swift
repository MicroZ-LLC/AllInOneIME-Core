import Foundation

enum MailOwner {
    static func isTheUser(in line: String) -> Bool {
        var clauses = line.lowercased().replacingOccurrences(of: "’", with: "'").split { "，,。.；;！!？?：:\n".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(where: \.isLetter) }
        guard let last = clauses.popLast(), namesMail(line.lowercased()) else { return false }
        switch last.containsHan ? inChinese(last) : inEnglish(last) {
        case .theUser: return true
        case .somebodyElse: return false
        case .unsaid: return clauses.contains { asksForTheUserInChinese($0) || inEnglish($0) == .theUser }
        }
    }

    private static func namesMail(_ line: String) -> Bool {
        if (chineseMail + ["gmail", "inbox"]).contains(where: line.contains) { return true }
        return !places.contains(where: line.contains)
    }

    private static let places = [
        "快递", "快遞", "寄", "包裹", "送", "收货", "收貨", "住", "来找", "來找", "过来", "過來", "ship", "deliver", "package", "parcel", "place", "house",
        "office",
        "live", "come ", "address",
    ]

    private enum Owner {
        case theUser
        case somebodyElse
        case unsaid
    }

    private static let chineseMail = ["邮箱", "郵箱", "电邮", "電郵", "邮件", "郵件", "信箱", "e-mail", "email", "mail"]
    private static let chineseSelf = ["我", "我们", "我們", "咱", "咱们", "本人"]
    private static let chineseFillers = [
        "的", "新", "工作", "个人", "個人", "私人", "备用", "備用", "常用", "平时", "平時", "用", "现在", "現在", "那个", "那個", "这个", "這個", "自己", "地址", "主要", "是",
        "就是", "就", "为", "為", "请", "請", "也", "发到", "發到", "寄到", "发", "發", "一个", "一個", "另",
    ]
    private static let usersMail = ["我邮", "我郵", "我的邮", "我的郵", "我的那个邮", "我换邮", "我換郵", "我信箱"]
    private static let chineseAsks = [
        "发给我", "發給我", "给我", "給我", "发我", "發我", "寄我", "传我", "傳我", "联系我", "聯繫我", "聯絡我", "找我", "加我", "到我", "抄送我",
    ]
    private static let behindAnAsk = [
        "发邮件", "發郵件", "写邮件", "寫郵件", "微信", "或者", "可以", "直接", "一下", "就行", "就好", "即可", "谢谢", "謝謝", "也", "都", "行", "好", "吧", "哈", "呀", "啊", "哦",
        "这", "這", "这里", "這裡", "这边", "這邊", "或",
    ].sorted { $0.count > $1.count }
    private static let addressees = ["你", "您", "请", "請", "麻烦", "麻煩", "可以", "直接", "随时", "隨時", "能"]
    private static let openers = ["把", "将", "將", "先", "就", "快", "都", "再", "也"]

    private static let somebodysDetails = ["联系方式", "聯繫方式", "名片", "电话", "電話", "微信号"]

    private static func asksForTheUserInChinese(_ clause: String) -> Bool {
        guard !somebodysDetails.contains(where: clause.contains), !clause.contains(where: "他她它".contains) else { return false }
        if usersMail.contains(where: clause.contains) {
            return inChinese(clause) == .theUser || usersMail.contains(where: clause.hasPrefix)
        }
        return chineseAsks.contains { ask in
            guard let asked = clause.range(of: ask, options: .backwards) else { return false }
            let rest = behindAnAsk.reduce(String(clause[asked.upperBound...])) { $0.replacingOccurrences(of: $1, with: "") }
            return rest.allSatisfy(\.isWhitespace) && isSaidToSomebody(String(clause[..<asked.lowerBound]))
        }
    }

    private static func isSaidToSomebody(_ start: String) -> Bool {
        start.isEmpty || openers.contains(where: start.hasPrefix) || addressees.contains(where: start.contains)
    }

    private static func inChinese(_ clause: String) -> Owner {
        let end = chineseMail.compactMap { clause.range(of: $0, options: .backwards)?.lowerBound }.max() ?? clause.endIndex
        var owner = clause[..<end].filter { !$0.isWhitespace }
        while let filler = chineseFillers.first(where: owner.hasSuffix) { owner.removeLast(filler.count) }
        if owner.isEmpty { return .unsaid }
        guard let name = chineseSelf.first(where: owner.hasSuffix) else { return .somebodyElse }
        let giver = String(owner.dropLast(name.count))
        guard let verb = ["发给", "發給", "寄给", "寄給", "传给", "傳給", "转给", "轉給", "给", "給", "发", "發", "寄", "传", "傳"].first(where: giver.hasSuffix)
        else { return .theUser }
        let start = String(giver.dropLast(verb.count)), isTheOneSent = clause.filter { !$0.isWhitespace }.hasPrefix(owner + "的")
        let isGiven = ["给", "給"].contains(verb) || isTheOneSent && (!isSaidToSomebody(start) || start.hasSuffix("你"))
        return isGiven ? .somebodyElse : .theUser
    }

    private static let mail: Set = ["email", "e-mail", "mail", "gmail", "address", "inbox", "email's", "address's"]
    private static let kinds: Set = [
        "work", "personal", "new", "main", "private", "business", "other", "current", "usual", "best", "direct", "own",
    ]
    private static let neutral: Set = ["it's", "it", "is", "the", "at", "here", "here's", "this", "that's", "so", "and", "just", "use"]
    private static let others: Set = [
        "his", "her", "hers", "their", "theirs", "your", "yours", "its", "whose", "he", "she", "they", "him", "them", "he's", "she's",
        "they're",
    ]
    private static let asks: Set = [
        "to", "email", "e-mail", "mail", "reach", "contact", "send", "ping", "cc", "forward", "drop", "shoot", "write",
    ]

    private static let behindMe: Set = [
        "at", "by", "via", "on", "anytime", "any", "whenever", "if", "directly", "please", "with", "or", "back", "here", "through", "a",
        "an", "mail", "email", "is",
    ]
    private static let starts: Set = [
        "you", "please", "can", "could", "feel", "just", "send", "email", "e-mail", "mail", "reach", "contact", "ping", "cc", "forward",
        "drop", "shoot", "write", "so", "then", "and", "or", "if", "the", "best", "kindly", "also", "sure", "any",
    ]
    private static let whereIAm: Set = ["at", "on", "reachable", "available", "always", "best", "easiest"]

    private static func asksForMe(_ words: [String]) -> Bool {
        guard words.first.map(starts.contains) == true else { return false }
        return words.indices.dropFirst().contains { at in
            ["me", "us"].contains(words[at]) && asks.contains(words[at - 1]) && (at + 1 == words.count || behindMe.contains(words[at + 1]))
        }
    }

    private static func inEnglish(_ clause: String) -> Owner {
        let words = clause.split { !($0.isLetter || $0 == "'" || $0 == "-") }.map(String.init)
        if words.joined(separator: " ").contains("i can be reached") { return .theUser }
        if words.contains(where: { others.contains($0) || $0.hasSuffix("'s") && !neutral.contains($0) && !mail.contains($0) }) {
            return .somebodyElse
        }
        if let my = words.lastIndex(where: { ["my", "our"].contains($0) }) {
            let named = words[(my + 1)...].drop(while: kinds.contains)
            return named.first.map(mail.contains) == true ? .theUser : .somebodyElse
        }
        let isWhereIAm = zip(words, words.dropFirst()).contains { $0 == "i'm" && whereIAm.contains($1) }
        if asksForMe(words) || isWhereIAm || words.contains("mine") || words.contains("i") && words.contains("reached") {
            return .theUser
        }
        return words.allSatisfy { neutral.contains($0) || mail.contains($0) || kinds.contains($0) } ? .unsaid : .somebodyElse
    }
}
