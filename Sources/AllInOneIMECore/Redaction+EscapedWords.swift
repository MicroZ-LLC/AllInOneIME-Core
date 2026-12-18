import Foundation

/// A prompt text together with the UTF-16 ranges of XML-escaped context layers built by `Prompt` or `PageContext`.
/// Passing these boundaries from prompt construction lets `Redaction` unescape matched custom words only inside
/// layers we actually escaped, never inside raw user input that happens to contain XML-like tags.
public struct PromptText: Equatable, Sendable {
    public var text: String
    public var escapedLayers: [NSRange]

    public init(_ text: String, escapedLayers: [NSRange] = []) {
        self.text = text
        self.escapedLayers = escapedLayers
    }

    /// Appends `other`, shifting its escaped-layer ranges by the current UTF-16 length.
    public mutating func append(_ other: PromptText) {
        let offset = (text as NSString).length
        text += other.text
        escapedLayers += other.escapedLayers.map { NSRange(location: $0.location + offset, length: $0.length) }
    }

    /// Returns a copy with `other` appended and its escaped-layer ranges shifted.
    public func appending(_ other: PromptText) -> PromptText {
        var copy = self
        copy.append(other)
        return copy
    }
}

extension Redaction {
    /// The user's word or phrase (folded like the text), in any case, any run of spaces or a line break between its
    /// words, as a whole word where it starts or ends with a Latin letter or digit ("Phoenix" not in "Phoenixes");
    /// Chinese and other text has no spaces to tell words by.
    static func wordRegex(_ word: String) -> NSRegularExpression? {
        let folded = word.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folded.isEmpty else { return nil }
        func latin(_ c: Character?) -> Bool { c.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false }
        let body = folded.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: #"\s+"#)
        let pattern = (latin(folded.first) ? "(?<![A-Za-z0-9_])" : "") + body + (latin(folded.last) ? "(?![A-Za-z0-9_])" : "")
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// `wordRegex` of each of `words` that has one, in order, made again only for another list than the last one's:
    /// every `find` of a request (its texts, the scrubs of `protect`, each jargon entry `allows`) and of each word typed
    /// that may be learned (`EnglishWords.looksSecret`) is given the same list, the user's.
    static func wordRegexes(_ words: [String]) -> [NSRegularExpression] {
        guard !words.isEmpty else { return [] }
        if let last = lastWords.withLock({ $0 }), last.words == words { return last.regexes }
        let regexes = customWordRegexes(words)
        lastWords.withLock { $0 = (words, regexes) }
        return regexes
    }

    /// The list `wordRegexes` made last, and what it made.
    private static let lastWords = Locked<(words: [String], regexes: [NSRegularExpression])?>(initialState: nil)

    // MARK: In a web address

    /// The user's `words` (`wordRegexes`) in the web addresses of `text` (folded, as `find` reads it) as whoever opens one
    /// reads them, and each page it leads to (`addressReadings`): "%20" or "+" between a phrase's words, a Chinese word
    /// percent-encoded, in an address nested in another's query ("%2520"). Each where it is written ("Orion%20Research"),
    /// hidden as written. What is found as written is found by `find` itself.
    static func wordsInAddresses(_ text: String, words: [String]) -> [Found] {
        guard !words.isEmpty, text.contains("%") || text.contains("+"), let addressPiece else { return [] }
        let (ns, regexes) = (text as NSString, wordRegexes(words))
        return addressPiece.matches(in: text, range: NSRange(location: 0, length: ns.length)).flatMap { piece -> [Found] in
            addressReadings(ns.substring(with: piece.range)).flatMap { reading -> [Found] in
                let (decoded, from) = reading
                let all = NSRange(location: 0, length: (decoded as NSString).length)
                return regexes.flatMap { $0.matches(in: decoded, range: all) }.filter { $0.range.length > 0 }.map { match in
                    let start = from[match.range.location].location, end = NSMaxRange(from[NSMaxRange(match.range) - 1])
                    return Found(kind: .item, range: NSRange(location: piece.range.location + start, length: end - start))
                }
            }
        }
    }

    /// `piece` decoded (`addressDecoded`) again and again, as each page an address nested in another's query reads its
    /// own, at most `levels` times: each reading, and for each UTF-16 unit of it the range of `piece` it is written in
    /// ("%252B" reads "%2B", then "+", then a space). Empty where `piece` reads as written.
    static func addressReadings(_ piece: String, levels: Int = 3) -> [(text: String, from: [NSRange])] {
        var readings: [(text: String, from: [NSRange])] = []
        var (text, from) = (piece, (0..<(piece as NSString).length).map { NSRange(location: $0, length: 1) })
        while readings.count < levels, let (decoded, level) = addressDecoded(text) {
            from = level.map { range in
                let (start, end) = (from[range.location].location, NSMaxRange(from[NSMaxRange(range) - 1]))
                return NSRange(location: start, length: end - start)
            }
            text = decoded
            readings.append((text, from))
        }
        return readings
    }

    /// A run of what a web address may hold (no space, quote or angle bracket) with a "%" or a "+" in it, from where the
    /// run starts (each run tried once).
    private static let addressPiece = try? NSRegularExpression(pattern: #"(?<![^\s"'<>])[^\s"'<>%+]*+[%+][^\s"'<>]*+"#)

    /// `piece` as an address reads: each "%" and two hex digits a byte (as many as make one character in UTF-8), each "+"
    /// a space; and for each UTF-16 unit of what it reads, the range of `piece` it is written in. Nil where it reads as
    /// written.
    static func addressDecoded(_ piece: String) -> (text: String, from: [NSRange])? {
        let units = Array(piece.utf16)
        func byte(_ i: Int) -> UInt8? {
            guard i + 2 < units.count, units[i] == 0x25, let high = hex(units[i + 1]), let low = hex(units[i + 2]) else { return nil }
            return high << 4 | low
        }
        var (out, from, i) = ([UInt16](), [NSRange](), 0)
        while i < units.count {
            // A character's bytes, as many as its first says (UTF-8), each escaped: one character, or the "%" as written.
            let lead = byte(i).map { Int($0) } ?? 0x80
            let count = lead < 0x80 ? 1 : lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 0
            let bytes = (0..<count).compactMap { byte(i + 3 * $0) }
            let character = String(decoding: bytes, as: UTF8.self)
            if count > 0, bytes.count == count, character.unicodeScalars.count == 1, character != "\u{FFFD}" {
                for unit in character.utf16 {
                    out.append(unit)
                    from.append(NSRange(location: i, length: 3 * count))
                }
                i += 3 * count
            } else {
                out.append(units[i] == 0x2B ? 0x20 : units[i])  // "+": a space
                from.append(NSRange(location: i, length: 1))
                i += 1
            }
        }
        return out == units ? nil : (String(decoding: out, as: UTF16.self), from)
    }

    /// The value of a hex digit's UTF-16 unit.
    private static func hex(_ unit: UInt16) -> UInt8? {
        switch unit {
        case 0x30...0x39: UInt8(unit - 0x30)
        case 0x41...0x46: UInt8(unit - 0x37)
        case 0x61...0x66: UInt8(unit - 0x57)
        default: nil
        }
    }

    // MARK: A key wrapped over a line break

    /// A key with a known prefix (`keyPrefixes`) wrapped over one line break, spaces around it (as cards and phones are
    /// found): the line ends with the prefix and part of the key, the next starts with the rest (`isWrappedKey`). Not
    /// before "=" (the next line's setting: "AWS_REGION2=…").
    private static let wrappedKey = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9_\-])(?:sk-|(?:sk|pk|rk)_|gh[pousr]_"#
        + #"|github_pat_|xox[abposr]-|AIza|A(?:KI|SI|GP|ID|RO|NP|NV|IP)A|glpat-|hf_)[A-Za-z0-9_\-]*+[ \t]*\r?\n[ \t]*"#
        + #"[A-Za-z0-9_\-]++(?![A-Za-z0-9_\-=])"#)

    /// The keys wrapped over a line break in `text` (`wrappedKey`, `isWrappedKey`).
    static func wrappedKeys(_ text: String) -> [Found] {
        guard text.contains(where: \.isNewline), let wrappedKey else { return [] }
        let ns = text as NSString
        return wrappedKey.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .filter { isWrappedKey(ns.substring(with: $0.range)) }.map { Found(kind: .key, range: $0.range) }
    }

    /// Whether `text`, a line's end and the next one's start, is one key: with the line break and the spaces around it
    /// taken out, a key `keyPrefixes` finds whole, the part on the next line random (`isKey`: not a word, as in "sk-…"
    /// then "Internationalization") and no key of its own (two keys on two lines are two).
    static func isWrappedKey(_ text: String) -> Bool {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        func whole(_ s: String) -> Bool {
            keyPrefixes.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))?.range.length == (s as NSString).length
        }
        return lines.count == 2 && whole(lines.joined()) && isKey(lines[1]) && !whole(lines[1])
    }

    /// `text` with every value found replaced by its placeholder; a value seen before keeps its placeholder.
    public mutating func hide(_ text: String, escapedLayers: [NSRange] = []) -> String {
        hide([PromptText(text, escapedLayers: escapedLayers)])[0]
    }

    /// `texts` (the user's text, then a command's own prompt) hidden in order, numbered across them. Placeholder-
    /// shaped words in any of them are reserved first.
    public mutating func hide(_ texts: [String]) -> [String] {
        hide(texts.map { PromptText($0) })
    }

    /// `prompt.text` with every value found replaced by its placeholder, unescaping XML-escaped custom words only
    /// inside `prompt.escapedLayers`.
    public mutating func hide(_ prompt: PromptText) -> String {
        hide(prompt.text, escapedLayers: prompt.escapedLayers)
    }

    /// XML-escaped form of `text` inside element bodies (`Prompt.escaped`, `PageContext.layers`): `&`, `<`, `>`.
    static func xmlEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// XML-escaped form of `text` inside attributes (`Prompt.withFrontContext`, `PageContext.layers`): also `"`.
    static func xmlAttributeEscaped(_ text: String) -> String {
        xmlEscaped(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Reverses XML escaping for custom redaction words matched in XML-escaped prompt layers.
    static func xmlUnescaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Regexes for `words`, plus the XML-escaped forms of any word containing `&`, `<`, `>`, or `"` so custom words
    /// like `AT&T` or `R&D` are still hidden inside XML-escaped context layers. Each word is folded (NFKC) before it is
    /// escaped, as `wordRegex` and `Folded` fold: a full-width `AT＆T` is `AT&T`, which a layer holds as `AT&amp;T`.
    static func customWordRegexes(_ words: [String]) -> [NSRegularExpression] {
        var out: [NSRegularExpression] = []
        for word in words.map(\.precomposedStringWithCompatibilityMapping) {
            var forms = [word]
            let body = xmlEscaped(word)
            if !forms.contains(body) { forms.append(body) }
            let attr = xmlAttributeEscaped(word)
            if !forms.contains(attr) { forms.append(attr) }
            for form in forms {
                if let regex = wordRegex(form) { out.append(regex) }
            }
        }
        return out
    }

    /// The value kept for a matched span: if a custom `.item` matched in XML-escaped form inside an explicit
    /// XML-escaped prompt layer (`escapedLayers`), returns the unescaped form so `restore` puts back `AT&T` rather
    /// than `AT&amp;T`. Outside `escapedLayers` (raw user input), preserves the matched spelling as typed.
    static func canonicalValue(_ item: Found, ns: NSString, customWords: [String], escapedLayers: [NSRange] = []) -> String {
        let matched = ns.substring(with: item.range)
        guard item.kind == .item, matched.contains("&"), isInEscapedLayer(item.range, escapedLayers: escapedLayers) else {
            return matched
        }
        let unescaped = xmlUnescaped(matched)
        guard unescaped != matched else { return matched }
        let key = wordKey(unescaped)
        return customWords.contains { wordKey($0) == key } ? unescaped : matched
    }

    /// `text` as `wordRegex` matches it: folded (NFKC), in any case, any run of white space (a line break in a
    /// screenshot's `AT&T\nResearch`) as one space.
    static func wordKey(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    /// Whether `range` (UTF-16) lies completely inside one of the prompt-constructed `escapedLayers`.
    static func isInEscapedLayer(_ range: NSRange, escapedLayers: [NSRange]) -> Bool {
        escapedLayers.contains { NSLocationInRange(range.location, $0) && NSMaxRange(range) <= NSMaxRange($0) }
    }
}
