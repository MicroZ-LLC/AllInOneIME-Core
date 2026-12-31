import Foundation

struct PlainAsk {
    var characters: [Character]
    var amount: Range<Int>
    var names: [ToldNames.Named]

    var isAllThatFollows: Bool {
        let rest = String(
            characters.indices[amount.upperBound...].map { index in names.contains { $0.range.contains(index) } ? " " : characters[index] }
        )
        .lowercased().replacingOccurrences(of: "’", with: "'")
        let trimmed = rest.drop { $0.isWhitespace }
        let priced = Self.directlyBehind.first(where: trimmed.hasPrefix).map { String(trimmed.dropFirst($0.count)) } ?? rest
        let bare = Self.chinese.reduce(priced) { $0.replacingOccurrences(of: $1, with: " ") }
        return bare.split { !($0.isLetter || $0.isNumber || $0 == "'") }.allSatisfy { Self.english.contains(String($0)) }
    }

    var isForOne: Bool {
        let words = String(characters).lowercased().split { !$0.isLetter || $0.isWide }.map(String.init)
        return !words.contains(where: Self.severalInEnglish.contains)
    }

    private static let directlyBehind = [
        "a night", "a month", "a year", "a day", "/night", "/month", "per night", "per month", "long", "wide", "high", "tall", "deep",
        "heavy", "高", "长", "長", "宽", "寬", "重", "远", "遠", "度",
    ]
    private static let chinese = [
        "也就是", "那就是", "就是", "也就", "大概", "大约", "大約", "差不多", "左右", "相当于", "相當於", "等于", "等於", "折合", "折下来", "折下來", "算下来", "算下來", "折算", "换算",
        "換算",
        "多少", "的话", "的話", "国内", "國內", "换", "換", "折", "合", "兑", "兌", "成", "算", "即", "约", "約", "是", "那", "这", "這", "的", "和", "呢",
        "有",
    ].sorted { $0.count > $1.count }
    private static let english: Set = [
        "so", "which", "in", "is", "that's", "that", "it's", "this", "or", "and", "about", "roughly", "around", "approximately", "equal",
        "equals", "to", "the",
        "same", "as", "comes", "works", "would", "be", "i'm", "told", "out", "all", "run",
        "away", "tomorrow", "today",
        "outside",
    ]
    private static let severalInEnglish: Set = [
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "twenty", "dozen", "couple", "both",
        "few", "several",
        "half", "double", "twice",
    ]
}
