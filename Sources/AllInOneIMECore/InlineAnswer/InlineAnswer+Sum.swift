import Foundation

extension InlineAnswer {
    static let sum = Finder(kind: .sum) { line, _ in sumMatch(line).map { [$0] } ?? [] }

    private static let equalsSigns: Set<Character> = ["=", "＝"]
    private static let sumSymbols: Set<Character> = Set("0123456789.+-−*/×÷^%()０１２３４５６７８９．＋－＊／＾％（）")
    private static let sumOperators: Set<Character> = Set("+-−*/×÷^%＋－＊／＾％")
    private static let joinsSum: Set<Character> = Set(",.:'$€£¥￥#_@&=＝?!<>~|\\")

    private static func sumMatch(_ typed: InlineAnswerLine) -> Match? {
        var line = typed
        guard line.take("=") || line.take("＝"), !isLink(line) else { return nil }
        let isSpaced = line.last?.isWhitespace == true
        line.skipSpaces()
        let before = line.characters[..<line.end]
        var start = before.endIndex
        while start > 0, sumSymbols.contains(before[start - 1]) || before[start - 1].isWhitespace { start -= 1 }
        if start == 0, line.startsLine { start = listMarkerEnd(before) }
        while start < before.endIndex, before[start].isWhitespace { start += 1 }
        let expression = before[start...]
        guard let first = expression.first, startsSum(first, after: before[..<start], startsLine: line.startsLine),
            !hasTwoNumbersInARow(expression), let value = Arithmetic.value(of: String(expression))
        else { return nil }
        let result = Arithmetic.format(value)
        return Match(length: typed.characters.count - start, replaces: true) { _ in
            Written(added: (isSpaced ? " " : "") + result, alone: result)
        }
    }

    private static func isLink(_ line: InlineAnswerLine) -> Bool {
        let word = String(line.characters[..<line.end].reversed().prefix { !$0.isWhitespace }.reversed()).lowercased()
        return word.contains("://") || word.contains("www.")
    }

    private static func startsSum(_ first: Character, after before: ArraySlice<Character>, startsLine: Bool) -> Bool {
        guard let last = before.last else { return startsLine }
        if let word = before.last(where: { !$0.isWhitespace }) {
            if equalsSigns.contains(word) { return false }
            if sumOperators.contains(first), word.isLetter || word.isNumber { return false }
        }
        return !(last.isNumber || last.isLetter && !last.isWide || joinsSum.contains(last))
    }

    private static func listMarkerEnd(_ before: ArraySlice<Character>) -> Int {
        var at = before.firstIndex { !$0.isWhitespace } ?? before.startIndex
        let digits = before[at...].prefix { $0.isASCII && $0.isNumber }.count
        if digits > 0 {
            at += digits
            guard at < before.endIndex, ".)）".contains(before[at]) else { return before.startIndex }
        } else {
            guard at < before.endIndex, "-*+".contains(before[at]) else { return before.startIndex }
        }
        guard at + 1 < before.endIndex, before[at + 1].isWhitespace else { return before.startIndex }
        return at + 1
    }

    private static func hasTwoNumbersInARow(_ expression: ArraySlice<Character>) -> Bool {
        var last: Character?, spaced = false
        for character in expression {
            if character.isWhitespace {
                spaced = true
                continue
            }
            if spaced, let last, last.isNumber || last == ".", character.isNumber || character == "." { return true }
            (last, spaced) = (character, false)
        }
        return false
    }
}
