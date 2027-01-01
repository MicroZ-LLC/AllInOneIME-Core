import Foundation

struct TypingCorrection: Equatable {
    var fixes: [TypingFix]
    var before: String
    var corrected: String

    static let mostFixes = 2

    init?(_ fixes: [TypingFix], in before: String) {
        let line = Autocomplete.caretLine(before), start = before.dropLast(line.count)
        let holdsTheWholeLine = !start.isEmpty || before.count < Autocomplete.beforeLimit
        guard holdsTheWholeLine, (1...Self.mostFixes).contains(fixes.count), fixes.allSatisfy(\.isASlip) else { return nil }
        let places = fixes.compactMap { fix in Self.onlyPlace(of: fix.wrong, in: line).map { (fix: fix, range: $0) } }
            .sorted { $0.range.lowerBound < $1.range.lowerBound }
        guard places.count == fixes.count, !places.contains(where: { $0.range.upperBound == line.endIndex && $0.fix.mayBeUnfinished }),
            zip(places, places.dropFirst()).allSatisfy({ $0.range.upperBound <= $1.range.lowerBound })
        else { return nil }
        var (corrected, from) = (String(start), line.startIndex)
        for place in places {
            corrected += line[from..<place.range.lowerBound] + place.fix.right
            from = place.range.upperBound
        }
        (self.fixes, self.before, self.corrected) = (places.map(\.fix), before, corrected + line[from...])
    }

    func replacement(adding added: String, caret: Int) -> Replacement? {
        let same = zip(before, corrected).prefix { $0 == $1 }.count
        let expected = String(before.dropFirst(same))
        let start = caret - expected.utf16.count
        guard start >= 0 else { return nil }
        return Replacement(expected: expected, text: String(corrected.dropFirst(same)) + added, range: start..<caret)
    }

    struct Replacement: Equatable {
        var expected: String
        var text: String
        var range: Range<Int>
    }

    private static func onlyPlace(of wrong: String, in line: String) -> Range<String.Index>? {
        var (places, from) = ([Range<String.Index>](), line.startIndex)
        while let found = line.range(of: wrong, options: .literal, range: from..<line.endIndex) {
            places.append(found)
            from = line.index(after: found.lowerBound)
        }
        let whole = places.filter { isWhole($0, in: line) }
        return whole.count == 1 ? whole.first : nil
    }

    private static func isWhole(_ place: Range<String.Index>, in line: String) -> Bool {
        guard let first = line[place].first else { return false }
        if first.isWide { return !isInAnAddressOrAName(place, in: line) }
        let before = line[..<place.lowerBound].reversed().prefix(while: isInsideAToken)
        let after = line[place.upperBound...].prefix(while: isInsideAToken)
        return before.allSatisfy { !joinsWords($0) }
            && after.enumerated().allSatisfy { index, character in
                character == "." ? index == after.count - 1 : !joinsWords(character)
            }
    }

    private static func isInAnAddressOrAName(_ place: Range<String.Index>, in line: String) -> Bool {
        let before = line[..<place.lowerBound].split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let token = line[..<place.lowerBound].last?.isWhitespace == false ? before : ""
        let after = line[place.upperBound...].prefix(2)
        if token.contains("://") || token.last.map({ "@#/\\_.".contains($0) }) == true { return true }
        guard let next = after.first else { return false }
        return "@/\\_".contains(next) || next == "." && after.last?.isASCII == true && after.last?.isLetter == true
    }

    private static func isInsideAToken(_ character: Character) -> Bool { !character.isWhitespace && !character.isWide }

    private static func joinsWords(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "@/\\_#.:-=&%$~`<>".contains(character)
    }
}
