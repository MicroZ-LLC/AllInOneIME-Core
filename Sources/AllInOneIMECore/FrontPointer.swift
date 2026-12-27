import Foundation

public enum FrontPointer {
    public static let pause: TimeInterval = 0.5

    public static func points(at text: String, final: Bool = true, converts: Bool = false) -> Bool {
        guard let request = Request(text, final: final) else { return false }
        return !request.pointers(converts: converts).isEmpty
    }

    public static func isOnlyPointer(_ text: String) -> Bool {
        guard let request = Request(text, final: true) else { return false }
        let pointers = request.pointers(converts: false)
        guard !pointers.isEmpty else { return false }
        let gone = Set(pointers.flatMap { request.joined($0) })
        return request.units.indices.allSatisfy { gone.contains($0) }
    }

    public static func remainder(_ text: String) -> String {
        guard let request = Request(text, final: true), let converted = request.converted() else { return text }
        let gone = Set(request.dropped + request.units[..<converted.end].flatMap(\.range))
        var kept = ""
        for (index, character) in request.original.enumerated() where !gone.contains(index) {
            if character.isWhitespace, kept.last?.isWhitespace != false { continue }
            kept.append(character.isWhitespace ? " " : character)
        }
        return String(kept.drop { isEdge($0) }.reversed().drop { isEdge($0) }.reversed())
    }

    private static func isEdge(_ character: Character) -> Bool {
        character.isWhitespace || character.isPunctuation || character.isSymbol
    }

    struct Unit: Equatable, Sendable {
        enum Kind: Sendable { case word, unspaced, mark }
        var text: String
        var kind: Kind
        var range: Range<Int>
        var open = false
    }

    struct Phrase: Sendable {
        enum Ending: Sendable { case exact, prefix, particle }
        let units: [String]
        let ending: Ending

        init(_ text: String) {
            units = FrontPointer.units(Array(text)).map(\.text)
            let korean = text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
            ending = !korean || text == "이" ? .exact : units.last?.count == 1 ? .particle : .prefix
        }
    }

    static let koreanParticles: Set<String> = ["을", "를", "은", "는", "이", "가", "의", "에"]

    static func units(_ characters: [Character]) -> [Unit] {
        var units: [Unit] = [], start: Int?
        func endWord(_ end: Int) {
            guard let begin = start else { return }
            let text = String(characters[begin..<end]).replacingOccurrences(of: "’", with: "'")
            units.append(Unit(text: text, kind: .word, range: begin..<end))
            start = nil
        }
        for (index, character) in characters.enumerated() {
            if character.isWhitespace {
                endWord(index)
            } else if isUnspaced(character) {
                endWord(index)
                units.append(Unit(text: String(character), kind: .unspaced, range: index..<index + 1))
            } else if character.isLetter || character.isNumber {
                if start == nil { start = index }
            } else if start != nil, "-'’".contains(character), index + 1 < characters.count,
                characters[index + 1].isLetter, !isUnspaced(characters[index + 1])
            {
                continue
            } else {
                endWord(index)
                units.append(Unit(text: String(character), kind: .mark, range: index..<index + 1))
            }
        }
        endWord(characters.count)
        return units
    }

    static func isUnspaced(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F, 0x3005: return true
        default: return scalar.properties.isIdeographic
        }
    }
}
