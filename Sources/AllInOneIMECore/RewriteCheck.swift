import Foundation

public enum RewriteCheck {
    public enum Kind: String, CaseIterable, Sendable { case time, date, number, address, name }

    public struct Fact: Equatable, Sendable {
        public var kind: Kind
        public var written: String
        public var range: Range<Int>
    }

    public struct Warning: Equatable, Sendable {
        public var kind: Kind
        public var before: String?
        public var after: String?
        public var range: Range<Int>?
    }

    public struct Result: Equatable, Sendable {
        public var changed: [Range<Int>]
        public var share: Double
        public var warnings: [Warning]
    }

    public static let lineShare = 0.5
    public static let unitLimit = 1_000
    static let samePlace = 0.4

    public static func compare(original: String, rewrite: String, instructions: [String] = []) -> Result {
        guard !original.isEmpty, !rewrite.isEmpty, sameLanguage(original, rewrite) else {
            return Result(changed: [], share: 0, warnings: [])
        }
        let (changed, share) = changes(original: original, rewrite: rewrite)
        return Result(
            changed: share > lineShare ? [] : changed, share: share,
            warnings: warnings(original: original, rewrite: rewrite, instructions: instructions))
    }

    public static func sameLanguage(_ first: String, _ second: String) -> Bool {
        let first = words(of: first), second = words(of: second)
        guard first.contains(where: \.isLetter), second.contains(where: \.isLetter) else { return true }
        return Language.isJapanese(first) == Language.isJapanese(second) && OneAt.mostly(first) == OneAt.mostly(second)
    }

    private static func words(of text: String) -> String {
        var kept = Array(text)
        for found in extracted(text, only: [.address]) {
            kept.replaceSubrange(found.range, with: repeatElement(" ", count: found.range.count))
        }
        return String(kept)
    }

    private static func warnings(original: String, rewrite: String, instructions: [String]) -> [Warning] {
        let found = (extracted(original), extracted(rewrite))
        let before = RewriteShortRanges.spread(found.0, against: found.1), after = RewriteShortRanges.spread(found.1, against: found.0)
        let asked = instructions.flatMap { extracted($0) }
        var missing = unkept(before, by: after).filter { !($0.kind == .name && $0.isWritten(in: rewrite)) }
        let added = unkept(after, by: before).filter { !($0.kind == .name && $0.isWritten(in: original)) }
        var out: [Warning] = [], unpaired: [RewriteValue] = []
        for new in added {
            let wanted = asked.contains { $0.isKept(by: new) }
            if let index = partner(of: new, in: missing, lengths: (original.count, rewrite.count)) {
                let old = missing.remove(at: index)
                if !wanted { out.append(Warning(kind: new.kind, before: old.written, after: new.written, range: new.range)) }
            } else if !wanted {
                unpaired.append(new)
            }
        }
        out += unpaired.filter { $0.kind != .name && !$0.isGuess && !$0.isWritten(in: original) }
            .map { Warning(kind: $0.kind, before: nil, after: $0.written, range: $0.range) }
        out += missing.filter { !$0.isGuess && ($0.kind == .name ? $0.isLatinName : !$0.isWritten(in: rewrite)) }
            .map { Warning(kind: $0.kind, before: $0.written, after: nil, range: nil) }
        return out.sorted { ($0.range?.lowerBound ?? Int.max) < ($1.range?.lowerBound ?? Int.max) }
    }

    private static func partner(of new: RewriteValue, in missing: [RewriteValue], lengths: (Int, Int)) -> Int? {
        let candidates = missing.indices.filter {
            let old = missing[$0], vague = new.isGuess && old.isGuess && !(new.isShortRange && old.isShortRange)
            return old.kind == new.kind && !vague && new.countsAs(old)
        }
        func distance(_ index: Int) -> Double {
            let old = Double(missing[index].range.lowerBound) / Double(max(lengths.0, 1))
            return abs(old - Double(new.range.lowerBound) / Double(max(lengths.1, 1)))
        }
        guard let nearest = candidates.min(by: { distance($0) < distance($1) }) else { return nil }
        return candidates.count == 1 || distance(nearest) <= samePlace ? nearest : nil
    }
}
