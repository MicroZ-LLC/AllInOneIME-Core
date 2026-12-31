import Foundation

extension Autocomplete.Typed {
    enum Reading: Equatable {
        case sure(String)
        case doubtful(showsAll: Bool)
        case showsNothing
        case anotherText
    }

    private struct Fit {
        var missing: Int, left: Int, same: Int
        var isWhole: Bool { same == left }
        var isShown: Bool { left > 0 && (isWhole || same >= Autocomplete.Typed.compared) }
        var rank: (Int, Int, Int) { (same, isWhole ? 1 : 0, -missing) }
    }

    private static let mostMissing = 12
    private static let compared = 5
    private static let hardlyByChance = 2
    private static let looked = 64
    private static let alike: [Character: Character] = [
        "\u{A0}": " ", "\u{3000}": " ", "“": "\"", "”": "\"", "‘": "'", "’": "'",
    ]

    private static let corrections = [(told: "—", typed: "--"), (told: "–", typed: "--"), (told: "…", typed: "...")]

    init(_ text: String) {
        self.init()
        add(text)
    }

    func reading(of told: String, answer: (String) -> String?) -> Reading {
        let (typed, end, fits) = compared(with: told)
        guard !typed.isEmpty else { return .sure(told) }
        let shown = fits.filter(\.isShown)
        guard let best = shown.max(by: { $0.rank < $1.rank }) else {
            guard let alike = fits.filter({ $0.same >= Self.hardlyByChance }).max(by: { $0.rank < $1.rank }) else {
                let mayLackKeys = (1...min(Self.mostMissing, text.count)).contains { answer(told + text.suffix($0)) != nil }
                if typed.sharesPart(of: Self.compared, with: end) {
                    return typed.last == end.last && answer(told) != nil ? .doubtful(showsAll: true) : .showsNothing
                }
                return typed.count > Self.mostMissing && !mayLackKeys ? .anotherText : .showsNothing
            }
            return answer(told + text.suffix(alike.missing)) == nil ? .showsNothing : .doubtful(showsAll: alike.missing == 0)
        }
        let chance = !best.isWhole ? Self.looked : best.missing == 0 ? Self.hardlyByChance : Self.compared
        let rivals = fits.filter { $0.missing != best.missing && ($0.isWhole || $0.same == best.same) }
        let read = told + text.suffix(best.missing), found = rivals.isEmpty ? nil : answer(read)
        let isHardToTell = best.missing > 0 || found != nil && answer(text) == nil
        let isDoubtful = rivals.contains {
            let other = answer(told + text.suffix($0.missing)), isLikely = best.same - $0.left < chance
            return other != found && (isLikely || isHardToTell && $0.isWhole && ($0.left > 0 || other != nil))
        }
        return isDoubtful ? .doubtful(showsAll: best.missing == 0) : .sure(read)
    }

    func readings(of told: String, answeredFor before: String?) -> [String] {
        guard !told.isEmpty else { return [] }
        let fits = compared(with: told).fits, shown = Set(fits.filter(\.isShown).map(\.missing))
        let read = fits.map { (missing: $0.missing, text: told + text.suffix($0.missing)) }
        let still = read.filter { shown.contains($0.missing) || before.map(Self.line) == Self.line($0.text) }.map(\.text)
        return shown.isEmpty ? [told] + still : still
    }

    private static func line(_ text: String) -> String {
        let end = text.last?.isWhitespace == true ? text.dropLast() : text[...]
        return plain(end.suffix(looked))
    }

    private func compared(with told: String) -> (typed: String, end: String, fits: [Fit]) {
        let typed = Self.plain(text.suffix(Self.looked)), end = Self.uncorrected(Self.plain(told.suffix(Self.looked)), typed: typed)
        let fits = (0...min(Self.mostMissing, typed.count)).map { missing in
            Fit(missing: missing, left: typed.count - missing, same: typed.dropLast(missing).commonSuffix(with: end))
        }
        return (typed, end, fits)
    }

    func readings(after told: String) -> [String] {
        [text] + (0...min(Self.mostMissing, text.count)).map { told + text.suffix($0) }
    }

    private static func uncorrected(_ told: String, typed: String) -> String {
        corrections.reduce(told) { typed.contains($1.typed) ? $0.replacingOccurrences(of: $1.told, with: $1.typed) : $0 }
    }

    private static func plain(_ text: Substring) -> String { String(text.map { alike[$0] ?? $0 }).lowercased() }
}

extension String {
    fileprivate func sharesPart(of length: Int, with other: String) -> Bool {
        indices.contains { start in
            index(start, offsetBy: length, limitedBy: endIndex).map { other.contains(self[start..<$0]) } ?? false
        }
    }
}

extension StringProtocol {
    fileprivate func commonSuffix(with other: String) -> Int { zip(reversed(), other.reversed()).prefix { $0 == $1 }.count }
}
