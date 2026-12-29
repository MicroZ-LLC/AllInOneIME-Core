import Foundation

extension InlineAnswer {
    static let mail = Finder(kind: .mail) { typed, setting in
        guard let mail = setting.mail, !mail.isEmpty else { return [] }
        var line = typed
        if line.take(longestOf: mailPhrases) != nil {
            let length = line.length
            return line.take(longestOf: ["不是", "不知道", "问", "問"]) == nil ? [Match(length: length) { _ in Written(added: mail) }] : []
        }
        if line.take(longestOf: bareMailPhrases) != nil {
            let length = line.length
            line.skipSpaces()
            guard line.last == nil, line.startsLine else { return [] }
            return [Match(length: length, replaces: true) { _ in Written(added: "：" + mail, alone: mail) }]
        }
        guard line.take(longestOf: englishMailPhrases) != nil, line.startsWord else { return [] }
        let length = line.length
        line.skipSpaces()
        guard line.take(longestOf: ["what", "what's", "if", "whether"]) == nil else { return [] }
        return [Match(length: length) { _ in Written(added: " " + mail) }]
    }

    static func mayTakeMail(_ before: String) -> Bool {
        var line = InlineAnswerLine(Autocomplete.caretLine(before).suffix(scanned))
        return line.take(longestOf: mailPhrases + bareMailPhrases + englishMailPhrases) != nil
    }

    private static let bareMailPhrases = ["我的邮箱", "我的郵箱", "我的信箱"]
    private static let mailPhrases = (bareMailPhrases.flatMap { [$0, $0 + "地址"] } + ["我的email", "我的 email", "我的 email "]).flatMap { name in
        ["是", "：", ":"].map { name + $0 }
    }
    private static let englishMailPhrases = ["my email is", "my email address is"]
}
