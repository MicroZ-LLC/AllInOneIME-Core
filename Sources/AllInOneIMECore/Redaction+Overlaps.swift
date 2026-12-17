import Foundation

// What `Redaction.find` finds never overlaps in the original text, and a hidden word that can't be seen isn't one.
// The matches are found in the folded text (`Folded`), and each of its units maps back to the whole Character of the
// original it came from: two matches that don't overlap there (two of the joiners inside a family emoji "👨‍👩‍👧‍👦")
// can map back to the same Character, and replacing it twice runs past the text's end (an exception, the input
// method down). Overlapping ranges are merged into one, which hides more of the text, never less.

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

    /// Whether a hidden word's `scalar` is one that can be seen, so that a word with one is a word: not white space,
    /// and not a character Unicode says to show as nothing (`Default_Ignorable_Code_Point`: the zero-width joiner and
    /// spaces, variation selectors, bidirectional controls, soft hyphens). A word made only of those would only be
    /// found inside other characters (an emoji's joiners), hiding them in pieces: it is left out, as an empty one is.
    static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isWhitespace && !scalar.properties.isDefaultIgnorableCodePoint
    }
}
