import Foundation

extension InlineAnswer {
    static let link = Finder(kind: .link) { typed, setting in
        guard let link = setting.link else { return [] }
        var line = typed
        if let phrase = line.take(longestOf: linkPhrases) {
            let length = line.length, isAPlace = linkPlaces.contains(String(phrase.dropLast()))
            guard line.take(longestOf: isAPlace ? beforeOtherPlaces : beforeNoLink) == nil else { return [] }
            return [Match(length: length) { _ in Written(added: link) }]
        }
        guard line.take(longestOf: ["link:"]) != nil, line.last.map({ $0.isWhitespace || $0.isWide }) ?? line.startsLine else { return [] }
        return [Match(length: line.length) { _ in Written(added: " " + link) }]
    }

    private static let linkNames = ["链接", "鏈接", "連結", "网址", "網址"]
    private static let linkPlaces = ["看这里", "看這裡", "在这里", "在這裡"]
    private static let beforeOtherPlaces = ["出", "出现", "出現", "问题", "問題", "原因", "发生", "發生", "住"]
    private static let beforeNoLink = ["没有", "沒有", "无", "無", "不是"]
    private static let linkPhrases: [String] = [
        linkNames.map { $0 + "是" }, (linkNames + linkPlaces).map { $0 + "：" }, (linkNames + linkPlaces).map { $0 + ":" },
    ].flatMap { $0 }

    private static let recentFor: TimeInterval = 30 * 60
    private static let longestLink = 2000
    private static let longestPhrase = 10
    private static let mostBytes = 10_000

    static func mayTakeLink(_ before: String) -> Bool {
        guard let last = before.last, ":：是".contains(last) else { return false }
        var line = InlineAnswerLine(before.suffix(longestPhrase))
        return line.take(longestOf: linkPhrases + ["link:"]) != nil
    }

    static func recentLink(in items: [ClipboardHistoryItem], now: Date) -> String? {
        for item in items where item.image == nil && now.timeIntervalSince(item.copiedAt) <= recentFor {
            if let link = onlyLink(item.text) { return link }
        }
        return nil
    }

    private static func onlyLink(_ text: String) -> String? {
        guard text.utf8.count <= mostBytes else { return nil }
        let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...longestLink).contains(link.count), !link.contains(where: \.isWhitespace), let parts = URLComponents(string: link),
            let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https", parts.host?.isEmpty == false,
            parts.user == nil, parts.password == nil
        else { return nil }
        return link
    }
}
