import Foundation

extension Autocomplete.Typed {
    private static let mostMissing = 3
    private static let compared = 5
    private static let looked = 64
    private static let spaces = " \u{A0}\u{3000}"

    init(_ text: String) {
        self.init()
        add(text)
    }

    func addedWhereMissing(to told: String) -> String? {
        let typed = Self.plain(text.suffix(Self.looked)), end = Self.plain(told.suffix(Self.looked))
        let fits = (0...Self.mostMissing).filter {
            typed.count >= 2 * $0 || typed.count > $0 && typed.count - $0 == told.count
        }.map { missing in
            (missing: missing, left: typed.count - missing, same: typed.dropLast(missing).commonSuffix(with: end))
        }.filter { $0.same >= min(Self.compared, $0.left) }
        let best = fits.max { ($0.same, $0.same - $0.left, -$0.missing) < ($1.same, $1.same - $1.left, -$1.missing) }
        return best.map { told + text.suffix($0.missing) } ?? addedSpaces(to: told, typed: typed, end: end)
    }

    private func addedSpaces(to told: String, typed: String, end: String) -> String? {
        let spaces = typed.reversed().prefix { $0 == " " }.count
        let word = typed.dropLast(spaces).reversed().prefix { !$0.isWhitespace }.count
        guard spaces > 0, word > 0, typed.dropLast(spaces).commonSuffix(with: end) >= word else { return nil }
        return told + text.suffix(spaces)
    }

    private static func plain(_ text: Substring) -> String {
        String(text.map { spaces.contains($0) ? " " : $0 }).lowercased()
    }
}

extension StringProtocol {
    fileprivate func commonSuffix(with other: String) -> Int { zip(reversed(), other.reversed()).prefix { $0 == $1 }.count }
}
