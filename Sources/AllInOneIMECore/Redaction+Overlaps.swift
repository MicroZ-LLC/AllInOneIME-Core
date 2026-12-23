import Foundation

extension Redaction {
    static func shown(_ found: [Found], in text: NSString) -> [Found] {
        let longestFirst = found.enumerated().sorted { first, second in
            let lengths = (first.element.range.length, second.element.range.length)
            return lengths.0 == lengths.1 ? first.offset < second.offset : lengths.0 > lengths.1
        }.map(\.element)
        return longestFirst.reduce(into: [Found]()) { kept, next in
            let near = kept.filter { NSIntersectionRange($0.range, next.range).length > 0 }
            if !isHidden(next.range, by: near, in: text) { kept.append(next) }
        }.sorted { $0.range.location < $1.range.location }
    }

    private static func isHidden(_ range: NSRange, by kept: [Found], in text: NSString) -> Bool {
        let near = kept.map(\.range).sorted { $0.location < $1.location }
        var at = range.location
        for hidden in near {
            guard isBlank(at..<max(at, hidden.location), in: text) else { return false }
            at = max(at, NSMaxRange(hidden))
        }
        return !near.isEmpty && isBlank(at..<max(at, NSMaxRange(range)), in: text)
    }

    private static func isBlank(_ range: Range<Int>, in text: NSString) -> Bool {
        range.allSatisfy { Unicode.Scalar(text.character(at: $0))?.properties.isWhitespace ?? false }
    }

    static func merged(_ found: [Found]) -> [Found] {
        var out: [Found] = []
        for item in found {
            guard let last = out.last, item.range.location < NSMaxRange(last.range) else {
                out.append(item)
                continue
            }
            let union = NSUnionRange(last.range, item.range)
            out[out.count - 1] = Found(kind: item.range.length > last.range.length ? item.kind : last.kind, range: union)
        }
        return out
    }
}
