import Foundation

public struct HangulTables: Codable, Equatable, Sendable {
    public var keys: [String: String]
    public var shiftKeys: [String: String]
    public var initials: String
    public var medials: String
    public var finals: String
    public var compoundVowels: [String: String]
    public var compoundFinals: [String: String]

    public static let fileName = "hangul.json"

    public static let none = HangulTables(keys: [:], shiftKeys: [:], initials: "", medials: "", finals: "", compoundVowels: [:], compoundFinals: [:])

    public static func load(from folder: URL) throws -> HangulTables {
        let tables = try JSONDecoder().decode(HangulTables.self, from: Data(contentsOf: folder.appendingPathComponent(fileName)))
        guard (tables.initials.count, tables.medials.count, tables.finals.count) == (19, 21, 27) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [CodingKeys.initials], debugDescription: "not 19 initials, 21 medials and 27 finals"))
        }
        return tables
    }

    public func jamo(keyCode: UInt16, shift: Bool) -> Character? {
        let key = String(keyCode)
        if shift, let tense = shiftKeys[key]?.first { return tense }
        return keys[key]?.first
    }

    public func jamo(usage: UInt16, shift: Bool) -> Character? {
        MacKeyCodes.code(usage: usage).flatMap { jamo(keyCode: $0, shift: shift) }
    }
}

public struct HangulComposer: Equatable, Sendable {
    public let tables: HangulTables
    private var initial: [Character] = []
    private var medial: [Character] = []
    private var final: [Character] = []
    private let initials: [Character], medials: [Character], finals: [Character]

    public init(tables: HangulTables) {
        self.tables = tables
        initials = Array(tables.initials)
        medials = Array(tables.medials)
        finals = Array(tables.finals)
    }

    public var isEmpty: Bool { initial.isEmpty && medial.isEmpty && final.isEmpty }

    public var preedit: String {
        guard let vowel = medialJamo(medial) else { return initial.first.map(String.init) ?? "" }
        guard let first = initial.first, let l = initials.firstIndex(of: first), let v = medials.firstIndex(of: vowel) else {
            return String(vowel)
        }
        let t = finalJamo(final).flatMap { finals.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        return UnicodeScalar(0xAC00 + (l * 21 + v) * 28 + t).map { String($0) } ?? String(vowel)
    }

    public mutating func feed(_ jamo: Character) -> String {
        medials.contains(jamo) ? vowel(jamo) : consonant(jamo)
    }

    public mutating func backspace() -> Bool {
        if !final.isEmpty { final.removeLast() } else if !medial.isEmpty { medial.removeLast() } else if !initial.isEmpty { initial.removeLast() } else { return false }
        return true
    }

    public mutating func flush() -> String {
        defer { (initial, medial, final) = ([], [], []) }
        return preedit
    }

    private mutating func consonant(_ c: Character) -> String {
        if medial.isEmpty || initial.isEmpty {
            let out = flush()
            initial = [c]
            return out
        }
        if final.isEmpty, finals.contains(c) {
            final = [c]
            return ""
        }
        if final.count == 1, finalJamo(final + [c]) != nil {
            final.append(c)
            return ""
        }
        let out = flush()
        initial = [c]
        return out
    }

    private mutating func vowel(_ v: Character) -> String {
        if final.isEmpty {
            if !medial.isEmpty {
                if medial.count == 1, medialJamo(medial + [v]) != nil {
                    medial.append(v)
                    return ""
                }
                let out = flush()
                medial = [v]
                return out
            }
            medial = [v]
            return ""
        }
        let moved = final.removeLast()
        let out = flush()
        initial = [moved]
        medial = [v]
        return out
    }

    private func medialJamo(_ keys: [Character]) -> Character? {
        keys.count == 1 ? keys[0] : keys.count == 2 ? tables.compoundVowels[String(keys)]?.first : nil
    }

    private func finalJamo(_ keys: [Character]) -> Character? {
        keys.count == 1 ? (finals.contains(keys[0]) ? keys[0] : nil) : keys.count == 2 ? tables.compoundFinals[String(keys)]?.first : nil
    }
}
