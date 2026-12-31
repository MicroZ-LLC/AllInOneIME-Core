import Foundation

struct TypingCorrection: Equatable {
    var fixes: [TypingFix]
    var before: String
    var corrected: String

    init?(_ fixes: [TypingFix], in before: String) {
        var line = Autocomplete.caretLine(before)
        let start = before.dropLast(line.count)
        for fix in fixes {
            guard fix.isASlip, let place = Self.onlyPlace(of: fix.wrong, in: line) else { return nil }
            line.replaceSubrange(place, with: fix.right)
        }
        (self.fixes, self.before, corrected) = (fixes, before, start + line)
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
            if isWhole(found, in: line) { places.append(found) }
            from = found.upperBound
        }
        return places.count == 1 ? places.first : nil
    }

    private static func isWhole(_ place: Range<String.Index>, in line: String) -> Bool {
        let word = line[place]
        let joinsBefore = line[..<place.lowerBound].last.map(isNarrowLetter) == true && word.first.map(isNarrowLetter) == true
        let joinsAfter = line[place.upperBound...].first.map(isNarrowLetter) == true && word.last.map(isNarrowLetter) == true
        return !joinsBefore && !joinsAfter
    }

    private static func isNarrowLetter(_ character: Character) -> Bool { character.isLetter && !character.isWide }
}
