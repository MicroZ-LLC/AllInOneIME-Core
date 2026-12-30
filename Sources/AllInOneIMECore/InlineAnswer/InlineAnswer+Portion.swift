import Foundation

extension InlineAnswer {
    static let portion = Finder(kind: .portion) { line, _ in
        [chineseShare, englishShare, discount, chineseSplit, englishSplit].compactMap { $0(line) }
    }

    private static let sharedBy = 2...1000

    private static func equal(_ value: Decimal, _ line: InlineAnswerLine, each: String = "") -> Match? {
        let rounded = twoDecimals(value)
        guard rounded > 0 else { return nil }
        let result = "\(rounded)" + each
        return Match(length: line.length) { _ in " = " + result }
    }

    @Sendable private static func chineseShare(_ typed: InlineAnswerLine) -> Match? {
        var line = typed
        guard let share = line.takePercent() else { return nil }
        line.skipSpaces()
        guard line.take("的"), let amount = line.takeAmountMaybeInYuan() else { return nil }
        return equal(exact(amount) * exact(share), line)
    }

    @Sendable private static func englishShare(_ typed: InlineAnswerLine) -> Match? {
        var line = typed
        guard let amount = line.takeAmount(), !line.isNegative, line.skipSpaces(),
            let of = line.take(longestOf: ["of", "off"]), line.skipSpaces(),
            let share = line.takePercent()
        else { return nil }
        return equal(exact(amount) * (of == "off" ? 1 - exact(share) : exact(share)), line)
    }

    @Sendable private static func discount(_ typed: InlineAnswerLine) -> Match? {
        var line = typed
        guard line.take("折") else { return nil }
        line.skipSpaces()
        guard let paid = line.takeTenths() else { return nil }
        line.skipSpaces()
        guard line.take("打"), let amount = line.takePrice() else { return nil }
        return equal(exact(amount) * exact(paid), line)
    }

    @Sendable private static func chineseSplit(_ typed: InlineAnswerLine) -> Match? {
        var line = typed
        let comma = line.take("，") || line.take(",")
        guard line.take(longestOf: ["分", "平分"]) != nil, line.take(longestOf: ["人", "个人", "個人"]) != nil else { return nil }
        line.skipSpaces()
        guard let people = line.takePeople(), sharedBy.contains(people), let amount = line.takeAmountMaybeInYuan()
        else { return nil }
        let share = twoDecimals(exact(amount) / Decimal(people))
        guard share > 0 else { return nil }
        let each = "每人 \(share)"
        return Match(length: line.length) { _ in (comma ? "" : "，") + each }
    }

    @Sendable private static func englishSplit(_ typed: InlineAnswerLine) -> Match? {
        var line = typed
        guard line.take(longestOf: ["ways"]) != nil, line.skipSpaces(), let people = line.takeWhole(sharedBy), line.skipSpaces(),
            line.take(longestOf: ["split"]) != nil, line.skipSpaces(), let amount = line.takeAmount()
        else { return nil }
        return equal(exact(amount) / Decimal(people), line, each: " each")
    }
}

extension InlineAnswerLine {
    private static let tenths: [Character: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]

    fileprivate mutating func takePeople() -> Int? {
        let start = self
        if let whole = takeWhole(1...9999) { return whole }
        self = start
        guard let count = takeChineseCount(), last?.isASCII == true, last?.isNumber == true else { return nil }
        let written = characters[end..<start.end]
        return written.count == 1 || written.contains("十") ? count : nil
    }

    fileprivate mutating func takePercent() -> Double? {
        guard take("%") || take("％") else { return nil }
        let start = end
        guard let value = takeNumber(), value > 0, value < 100, isWholeAmount(characters[end..<start]) else { return nil }
        return value / 100
    }

    fileprivate mutating func takeTenths() -> Double? {
        if last?.isASCII == true {
            guard let value = takeNumber(), value > 0, value < 100, value != 10 else { return nil }
            return value < 10 ? value / 10 : value / 100
        }
        var value = 0.0, place = 0.1
        let written = characters[..<end].reversed().prefix { Self.chineseNumerals.contains($0) }.reversed()
        guard (1...2).contains(written.count) else { return nil }
        for character in written {
            guard let digit = Self.tenths[character], take(characters[end - 1]) else { return nil }
            value += Double(digit) * place
            place /= 10
        }
        return value
    }
}
