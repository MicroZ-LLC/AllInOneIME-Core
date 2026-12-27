import Foundation

extension RewriteCheck {
    struct Unit {
        var text: String
        var range: Range<Int>
        var isHan: Bool
    }

    static func changes(original: String, rewrite: String) -> ([Range<Int>], Double) {
        let old = units(original), new = units(rewrite)
        guard !new.isEmpty, old.count <= unitLimit, new.count <= unitLimit else { return ([], 0) }
        var changed = rewritten(old.map(\.text), new.map(\.text))
        let share = Double(changed.filter { $0 }.count) / Double(new.count)
        for index in changed.indices.dropFirst().dropLast()
        where !changed[index] && new[index].isHan
            && changed[index - 1] && changed[index + 1] && new[index - 1].isHan && new[index + 1].isHan
        {
            changed[index] = true
        }
        var ranges: [Range<Int>] = []
        for (index, unit) in new.enumerated() where changed[index] {
            if index > 0, changed[index - 1], let last = ranges.popLast() {
                ranges.append(last.lowerBound..<unit.range.upperBound)
            } else {
                ranges.append(unit.range)
            }
        }
        return (ranges, share)
    }

    static func units(_ text: String) -> [Unit] {
        let characters = RewriteText.normalized(text)
        var out: [Unit] = []
        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character.isLetter || character.isNumber else {
                index += 1
                continue
            }
            var end = index + 1
            let alone = isUnspaced(character)
            while !alone, end < characters.count, continuesWord(characters, at: end) { end += 1 }
            out.append(Unit(text: String(characters[index..<end]).lowercased(), range: index..<end, isHan: alone))
            index = end
        }
        return out
    }

    private static func isUnspaced(_ character: Character) -> Bool {
        let text = String(character)
        return text.containsHan || Language.isJapanese(text)
    }

    private static func continuesWord(_ characters: [Character], at index: Int) -> Bool {
        let character = characters[index]
        if character.isLetter || character.isNumber { return !isUnspaced(character) }
        guard ".,:'’".contains(character), index + 1 < characters.count else { return false }
        let next = characters[index + 1]
        return (next.isLetter || next.isNumber) && !isUnspaced(next)
    }

    private static func rewritten(_ old: [String], _ new: [String]) -> [Bool] {
        let old = old.map(spelled), new = new.map(spelled)
        var changed = added(old, new)
        var (i, j) = (0, 0)
        while j < new.count {
            guard changed[j] else {
                while i < old.count, old[i] != new[j] { i += 1 }
                (i, j) = (i + 1, j + 1)
                continue
            }
            let end = changed[j...].firstIndex(of: false) ?? new.count
            var stop = min(i, old.count)
            while stop < old.count, end == new.count || old[stop] != new[end] { stop += 1 }
            let after = new[j..<end].joined()
            if old[min(i, stop)..<stop].joined() == after, !after.contains(where: \.isNumber) {
                changed.replaceSubrange(j..<end, with: repeatElement(false, count: end - j))
            }
            (i, j) = (stop, end)
        }
        return changed
    }

    private static func spelled(_ word: String) -> String {
        word.contains(where: \.isNumber) ? word : word.filter { $0.isLetter }
    }

    private static func added(_ old: [String], _ new: [String]) -> [Bool] {
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let suffix = zip(old.dropFirst(prefix).reversed(), new.dropFirst(prefix).reversed()).prefix { $0 == $1 }.count
        let first = Array(old[prefix..<old.count - suffix]), second = Array(new[prefix..<new.count - suffix])
        var changed = Array(repeating: false, count: new.count)
        changed.replaceSubrange(prefix..<new.count - suffix, with: repeatElement(true, count: second.count))
        guard !first.isEmpty, !second.isEmpty else { return changed }
        let width = second.count + 1
        var length = Array(repeating: 0, count: (first.count + 1) * width)
        for i in stride(from: first.count - 1, through: 0, by: -1) {
            for j in stride(from: second.count - 1, through: 0, by: -1) {
                length[i * width + j] =
                    first[i] == second[j]
                    ? length[(i + 1) * width + j + 1] + 1
                    : max(length[(i + 1) * width + j], length[i * width + j + 1])
            }
        }
        var i = 0, j = 0
        while i < first.count, j < second.count {
            if first[i] == second[j] {
                changed[prefix + j] = false
                (i, j) = (i + 1, j + 1)
            } else if length[(i + 1) * width + j] >= length[i * width + j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return changed
    }
}
