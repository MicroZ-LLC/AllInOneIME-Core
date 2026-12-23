import Foundation

public struct PromptText: Equatable, Sendable {
    public var text: String
    public var escapedLayers: [NSRange]

    public init(_ text: String, escapedLayers: [NSRange] = []) {
        self.text = text
        self.escapedLayers = escapedLayers
    }

    public mutating func append(_ other: PromptText) {
        let offset = (text as NSString).length
        text += other.text
        escapedLayers += other.escapedLayers.map { NSRange(location: $0.location + offset, length: $0.length) }
    }

    public func appending(_ other: PromptText) -> PromptText {
        var copy = self
        copy.append(other)
        return copy
    }
}

extension Redaction {
    static func wordRegex(_ word: String, gap: String = #"\s+"#) -> NSRegularExpression? {
        let folded = word.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folded.isEmpty else { return nil }
        func latin(_ c: Character?) -> Bool { c.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false }
        let body = folded.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: gap)
        let pattern = (latin(folded.first) ? "(?<![A-Za-z0-9_])" : "") + body + (latin(folded.last) ? "(?![A-Za-z0-9_])" : "")
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    static func wordRegexes(_ words: [String]) -> [NSRegularExpression] {
        guard !words.isEmpty else { return [] }
        if let last = lastWords.withLock({ $0 }), last.words == words { return last.regexes }
        let regexes = customWordRegexes(words)
        lastWords.withLock { $0 = (words, regexes) }
        return regexes
    }

    private static let lastWords = Locked<(words: [String], regexes: [NSRegularExpression])?>(initialState: nil)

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

    private static let addressPiece = try? NSRegularExpression(pattern: #"(?<![^\s"'<>])[^\s"'<>%+]*+[%+][^\s"'<>]*+"#)

    static func addressDecoded(_ piece: String) -> (text: String, from: [NSRange])? {
        let units = Array(piece.utf16)
        func byte(_ i: Int) -> UInt8? {
            guard i + 2 < units.count, units[i] == 0x25, let high = hex(units[i + 1]), let low = hex(units[i + 2]) else { return nil }
            return high << 4 | low
        }
        var (out, from, i) = ([UInt16](), [NSRange](), 0)
        while i < units.count {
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
                out.append(units[i] == 0x2B ? 0x20 : units[i])
                from.append(NSRange(location: i, length: 1))
                i += 1
            }
        }
        return out == units ? nil : (String(decoding: out, as: UTF16.self), from)
    }

    private static func hex(_ unit: UInt16) -> UInt8? {
        switch unit {
        case 0x30...0x39: UInt8(unit - 0x30)
        case 0x41...0x46: UInt8(unit - 0x37)
        case 0x61...0x66: UInt8(unit - 0x57)
        default: nil
        }
    }

    private static let wrappedKey = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9_\-])(?:sk-|(?:sk|pk|rk)_|gh[pousr]_"#
        + #"|github_pat_|xox[abposr]-|AIza|A(?:KI|SI|GP|ID|RO|NP|NV|IP)A|glpat-|hf_)[A-Za-z0-9_\-]*+(?:[ \t]*\r?\n[ \t]*|[ \t]+)"#
        + #"[A-Za-z0-9_\-]++(?![A-Za-z0-9_\-=])"#)

    static func wrappedKeys(_ text: String) -> [Found] {
        guard let wrappedKey else { return [] }
        let ns = text as NSString
        var keys: [NSRange] = [], start = 0
        while let range = wrappedKey.firstMatch(in: text, range: NSRange(location: start, length: ns.length - start))?.range {
            start = ns.rangeOfCharacter(from: .whitespacesAndNewlines, range: range).location
            guard isWrappedKey(ns.substring(with: range)) else { continue }
            if let last = keys.last, NSMaxRange(last) > range.location {
                keys[keys.count - 1] = NSUnionRange(last, range)
            } else {
                keys.append(range)
            }
        }
        return keys.map { Found(kind: .key, range: $0) }
    }

    static func isWrappedKey(_ text: String) -> Bool {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        func whole(_ s: String) -> Bool {
            keyPrefixes.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))?.range.length == (s as NSString).length
        }
        return parts.count == 2 && whole(parts.joined()) && isKey(parts[1]) && !whole(parts[1])
    }

    public mutating func hide(_ text: String, escapedLayers: [NSRange] = []) -> String {
        hide([PromptText(text, escapedLayers: escapedLayers)])[0]
    }

    public mutating func hide(_ texts: [String]) -> [String] {
        hide(texts.map { PromptText($0) })
    }

    public mutating func hide(_ prompt: PromptText) -> String {
        hide(prompt.text, escapedLayers: prompt.escapedLayers)
    }

    static func xmlEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func xmlAttributeEscaped(_ text: String) -> String {
        xmlEscaped(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func xmlUnescaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func customWordRegexes(_ words: [String]) -> [NSRegularExpression] {
        var out: [NSRegularExpression] = []
        for word in words.map(\.precomposedStringWithCompatibilityMapping) {
            var forms = [word]
            let body = xmlEscaped(word)
            if !forms.contains(body) { forms.append(body) }
            let attr = xmlAttributeEscaped(word)
            if !forms.contains(attr) { forms.append(attr) }
            for form in forms {
                out += [wordRegex(form), wordRegex(form, gap: wordGap)].compactMap { $0 }
            }
        }
        return out
    }

    static func canonicalValue(_ item: Found, ns: NSString, customWords: [String], escapedLayers: [NSRange] = []) -> String {
        let found = ns.substring(with: item.range)
        let matched = without(marks(in: found, words: customWords).all, in: found)
        guard item.kind == .item, matched.contains("&"), isInEscapedLayer(item.range, escapedLayers: escapedLayers) else {
            return matched
        }
        let unescaped = xmlUnescaped(matched)
        guard unescaped != matched else { return matched }
        let key = wordKey(unescaped)
        return customWords.contains { wordKey($0) == key } ? unescaped : matched
    }

    static func wordKey(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    static func isInEscapedLayer(_ range: NSRange, escapedLayers: [NSRange]) -> Bool {
        escapedLayers.contains { NSLocationInRange(range.location, $0) && NSMaxRange(range) <= NSMaxRange($0) }
    }
}
