import Foundation

extension InlineAnswer {
    static let mail = Finder(kind: .mail) { typed, setting in
        guard let mail = setting.mail, !mail.isEmpty else { return [] }
        var line = typed
        if let phrase = line.take(longestOf: mailPhrases + shortMailPhrases) {
            let length = line.length
            line.skipSpaces()
            let othersWords = notAskedFor + givenToMe + (phrase.hasSuffix("是") ? sentToMe : [])
            return line.take(longestOf: othersWords) == nil ? [Match(length: length) { _ in mail }] : []
        }
        if line.take(longestOf: bareMailPhrases) != nil {
            let length = line.length
            line.skipSpaces()
            guard line.last == nil, line.startsLine else { return [] }
            return [Match(length: length) { _ in "：" + mail }]
        }
        guard line.take(longestOf: englishMailPhrases) != nil, line.startsWord else { return [] }
        let length = line.length
        line.skipSpaces()
        guard line.take(longestOf: ["what", "what's", "if", "whether"]) == nil else { return [] }
        if line.take(longestOf: ["to", "in", "from", "on", "at"]) != nil, line.startsWord { return [] }
        return [Match(length: length) { _ in " " + mail }]
    }

    private static let bareMailPhrases = ["我的邮箱", "我的郵箱", "我的信箱"]
    private static let mailPhrases =
        (bareMailPhrases.flatMap { [$0, $0 + "地址"] } + ["我的email", "我的 email", "我的 email "]).flatMap { name in
            ["是", "：", ":"].map { name + $0 }
        }
    private static let shortMailPhrases = ["我邮箱：", "我邮箱:", "我郵箱：", "我郵箱:", "我信箱：", "我信箱:"]
    private static let notAskedFor = ["不是", "不知道", "问", "問"]
    private static let givenToMe = ["给", "給", "告诉", "告訴"]
    private static let sentToMe = ["到"]
    private static let englishMailPhrases = ["my email is", "my email address is"]
}
