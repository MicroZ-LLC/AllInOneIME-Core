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
        let fits = (0...Self.mostMissing).map { missing in
            (missing: missing, left: typed.count - missing, same: typed.dropLast(missing).commonSuffix(with: end))
        }.filter { fit in
            let isSure = fit.missing == 0 || fit.left >= Self.compared || fit.missing == 1 && fit.left > 1
            return isSure && fit.same >= min(Self.compared, fit.left)
        }
        guard let most = fits.map(\.same).max() else { return nil }
        let best = fits.filter { $0.same == most }
        return best.count == 1 ? told + text.suffix(best[0].missing) : nil
    }

    func startsAtTheEnd(of told: String) -> Bool {
        let end = Self.plain(told.suffix(Self.looked)), typed = Self.plain(text[...])
        return (1...Self.looked).contains { $0 < typed.count && end.hasSuffix(typed.prefix($0)) }
    }

    private static func plain(_ text: Substring) -> String {
        String(text.map { spaces.contains($0) ? " " : $0 }).lowercased()
    }
}

extension StringProtocol {
    fileprivate func commonSuffix(with other: String) -> Int { zip(reversed(), other.reversed()).prefix { $0 == $1 }.count }
}
