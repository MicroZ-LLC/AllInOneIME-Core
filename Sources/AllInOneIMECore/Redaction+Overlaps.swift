import Foundation

// What `Redaction.find` finds never overlaps in the original text. The matches are found in the folded text
// (`Folded`), and each of its units maps back to the whole Character of the original it came from: two matches that
// don't overlap there (two of the joiners inside a family emoji "👨‍👩‍👧‍👦", a zero-width joiner saved in Words to
// hide) can map back to the same Character, and replacing it twice runs past the text's end (an exception, the input
// method down). Overlapping ranges are merged into one, which hides more of the text, never less: the emoji, whole.

extension Redaction {
    /// `found` (in order of where they start) with those that overlap merged into one: their union, of the kind of the
    /// longer.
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
