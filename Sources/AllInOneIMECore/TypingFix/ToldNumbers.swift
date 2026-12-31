import Foundation

struct ToldNumbers {
    struct Number {
        var value: Double?
        var range: Range<Int>
    }

    let characters: [Character]
    let all: [Number]

    init(_ line: String) {
        let line = Array(line)
        characters = line
        var (found, at) = ([Number](), 0)
        while at < line.count {
            let end = Self.end(of: line, from: at)
            guard end > at else {
                at += 1
                continue
            }
            let written = String(line[at..<end])
            if written != "一", written.contains(where: { !"千百万萬亿億点點".contains($0) }) {
                found.append(Number(value: Self.value(written), range: at..<end))
            }
            at = end
        }
        all = found
    }

    var only: Number? { all.count == 1 ? all.first : nil }

    private static func isDigit(_ character: Character) -> Bool { character.isASCII && character.isNumber }

    private static func isPart(_ character: Character) -> Bool {
        isDigit(character) || InlineAnswerLine.chineseNumerals.contains(character) || "亿億".contains(character)
    }

    private static func end(of line: [Character], from start: Int) -> Int {
        guard isPart(line[start]) else { return start }
        var at = start + 1
        while at < line.count {
            let next = at + 1 < line.count ? line[at + 1] : nil
            if isPart(line[at]) {
                at += 1
            } else if ".,".contains(line[at]), isDigit(line[at - 1]), next.map(isDigit) == true {
                at += 1
            } else if line[at] == " ", let next, "万萬亿億".contains(next) {
                at += 1
            } else {
                break
            }
        }
        return at
    }

    private static func value(_ written: String) -> Double? {
        guard written.count <= InlineAnswerLine.longestNumber else { return nil }
        let bare = written.filter { $0 != "," && $0 != " " }
        if let number = Double(bare) ?? RewriteNumbers.chineseValue(bare.replacingOccurrences(of: "萬", with: "万")) { return number }
        var line = InlineAnswerLine(bare)
        return line.takeAmount()
    }
}

struct ToldNames {
    struct Named: Equatable {
        var tag: String
        var range: Range<Int>
    }

    static let unknown = "?"

    private let byFirst: [Character: [(name: [Character], tag: String)]]
    private let behindANumber: Set<String>

    init(_ tags: [String: String], onlyBehindANumber: Set<String> = []) {
        let names = tags.map { (name: Array($0.key), tag: $0.value) }.sorted { $0.name.count > $1.name.count }
        byFirst = Dictionary(grouping: names) { $0.name.first ?? " " }
        behindANumber = onlyBehindANumber
    }

    func found(in characters: [Character], unknownSigns: Set<Character> = []) -> [Named] {
        let lower = characters.map { $0.lowercased().first ?? $0 }
        var (found, at) = ([Named](), 0)
        while at < characters.count {
            if let named = longest(at, characters, lower) {
                found.append(named)
                at = named.range.upperBound
                continue
            }
            guard Self.isLatin(characters[at]) else {
                at += 1
                continue
            }
            while at < characters.count, Self.isLatin(characters[at]) { at += 1 }
            if at < characters.count, unknownSigns.contains(characters[at]) {
                found.append(Named(tag: Self.unknown, range: at..<at + 1))
                at += 1
            }
        }
        return found
    }

    private func longest(_ start: Int, _ characters: [Character], _ lower: [Character]) -> Named? {
        for text in [characters, lower] {
            for (name, tag) in byFirst[text[start]] ?? [] where start + name.count <= text.count {
                let end = start + name.count
                let endsAWord = name.last.map(Self.isLatin) != true || end == text.count || !Self.isLatin(text[end])
                guard endsAWord, text[start..<end].elementsEqual(name) else { continue }
                if behindANumber.contains(String(name)), !Self.followsANumber(start, characters) { continue }
                return Named(tag: tag, range: start..<end)
            }
        }
        return nil
    }

    private static func isLatin(_ character: Character) -> Bool { character.isLetter && !character.isWide }

    private static func followsANumber(_ start: Int, _ characters: [Character]) -> Bool {
        guard let last = characters[..<start].last(where: { !$0.isWhitespace }) else { return false }
        return last.isNumber || InlineAnswerLine.chineseNumerals.contains(last) || "亿億多少几幾成".contains(last)
    }
}
