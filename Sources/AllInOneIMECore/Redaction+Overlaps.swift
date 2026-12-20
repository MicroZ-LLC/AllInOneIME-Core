import Foundation

extension Redaction {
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
