import Foundation

public enum MixedSpacing {
    public struct Piece: Equatable, Sendable {
        public var text: String
        public var picked: Bool

        public init(_ text: String, picked: Bool = true) {
            (self.text, self.picked) = (text, picked)
        }
    }

    private static let closingPunctuation = Set<Character>("，。、；：？！,.;:?!)]}）］】」』”’》〉")

    public static func isEnglishCandidate(_ text: String) -> Bool {
        guard text.count >= 2, text.allSatisfy(\.isASCII), let first = text.first, let last = text.last else { return false }
        return first.isLetter && (last.isLetter || last.isNumber)
    }

    public static func isEdge(before: String?, afterEnglishPick: Bool, picked: String) -> Bool {
        if let before, keepsItsSpacing(before) { return false }
        var word = Substring(picked)
        while let last = word.last, closingPunctuation.contains(last) { word = word.dropLast() }
        if isEnglishCandidate(String(word)) { return before?.last.map(isHan) == true }
        guard afterEnglishPick, picked.first.map(isHan) == true else { return false }
        return before?.last.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? true
    }

    public static func joined(_ pieces: [Piece], after start: String? = "") -> String {
        var out = "", before = start, afterEnglishPick = false
        for piece in pieces {
            let spaced = piece.picked && isEdge(before: before, afterEnglishPick: afterEnglishPick, picked: piece.text)
            let put = spaced ? " " + piece.text : piece.text
            out += put
            before = (before ?? "") + put
            afterEnglishPick = piece.picked && isEnglishCandidate(piece.text)
        }
        return out
    }

    private static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.first?.properties.isIdeographic == true
    }

    private static func opensCode(_ start: Substring) -> Bool {
        let printed = /\s*(?:echo|printf|print|puts|return)\s+[brf]?["'`][^"'`]*$/
        let given =
            /\s*(?:[A-Za-z_][\w.]*\s+)*[$A-Za-z_][\w.]*(?:(?:\s*:\s*[\w.<>\[\]?]+)?\s*[+:.]?=\s*|\s*:\s*|\([\w\s,.:$]*)[brf]?(["'`])(?:(?!\1).)*$/
        let query = /\s*(?:SELECT|INSERT INTO|UPDATE|DELETE FROM|CREATE TABLE|ALTER TABLE)\s/
        let lowerQuery =
            /\s*(?:select\s.*\sfrom|insert\s+into\s+\S+|update\s+\S+\s+set|delete\s+from\s+\S+|(?:create|alter)\s+table\s+\S+)\s/
        return [printed, query, lowerQuery].contains { start.prefixMatch(of: $0) != nil } || start.prefixMatch(of: given) != nil
    }

    private static func keepsItsSpacing(_ before: String) -> Bool {
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        let text = line.prefixMatch(of: /\s*(?:#{1,6}|[*>]+)\s+/).map { line[$0.range.upperBound...] } ?? line
        if AutoLanguage.looksLikeCode(String(text.suffix(AutoLanguage.scanned)), least: 2) || opensCode(line.prefix(AutoLanguage.scanned)) {
            return true
        }
        let run = line.split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace).last ?? ""
        return run.hasPrefix("@") || run.hasPrefix("#") || run.contains("/") || AutoLanguage.isAddressOrPath(run)
    }
}

public struct MixedSpacingHabit: Codable, Equatable, Sendable {
    public enum Change: Equatable, Sendable { case started, stopped }

    public static let toStart = 3
    public static let toStop = 2

    public private(set) var on: Bool
    private var typed: Int
    private var refusals: Int

    public init() { (on, typed, refusals) = (false, 0, 0) }

    var underWay: Bool { on || typed > 0 }

    public mutating func edge(spacedByUser: Bool) -> Change? {
        guard !on else { return nil }
        typed = spacedByUser ? typed + 1 : 0
        guard typed >= Self.toStart else { return nil }
        (on, typed, refusals) = (true, 0, 0)
        return .started
    }

    public mutating func kept() { refusals = 0 }

    public mutating func refused() -> Change? {
        guard on else { return nil }
        refusals += 1
        guard refusals >= Self.toStop else { return nil }
        (on, typed, refusals) = (false, 0, 0)
        return .stopped
    }
}
