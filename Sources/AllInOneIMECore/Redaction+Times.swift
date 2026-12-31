import Foundation

extension Redaction {
    public static func find(_ text: String, settings: RedactionSettings) -> [Found] {
        let gaps = (ChatTranscript.times(in: text) + repeatedLabels(in: text)).sorted { $0.location < $1.location }
        let direct = search(text, settings: settings)
        guard !gaps.isEmpty else { return direct }
        return merged((direct + search(text, around: gaps, settings: settings)).sorted { $0.range.location < $1.range.location })
    }

    private static let label = try? NSRegularExpression(pattern: "(?<=\\n|^)(?:them|me): ")

    private static func labels(in text: String) -> [NSRange] {
        label?.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range) ?? []
    }

    private static func repeatedLabels(in text: String) -> [NSRange] {
        let labels = labels(in: text), ns = text as NSString
        return zip(labels, labels.dropFirst()).compactMap { ns.substring(with: $0) == ns.substring(with: $1) ? $1 : nil }
    }

    private static func search(_ text: String, around gaps: [NSRange], settings: RedactionSettings) -> [Found] {
        let ns = text as NSString
        var joined = "", origins: [Int] = [], next = 0
        for gap in gaps + [NSRange(location: ns.length, length: 0)] {
            joined += ns.substring(with: NSRange(location: next, length: gap.location - next))
            origins += next..<gap.location
            next = NSMaxRange(gap)
        }
        return search(joined, settings: settings).map { item in
            let start = origins[item.range.location]
            return Found(kind: item.kind, range: NSRange(location: start, length: origins[NSMaxRange(item.range) - 1] + 1 - start))
        }
    }

    struct WordMatch {
        var range: NSRange
        var labels: [NSRange]
        var times: [NSRange]
        var marks: [NSRange] { labels + times }
    }

    static let wordGap = #"\s+((?<=\n)(?:them|me): )?(\[[^\[\]\r\n]+\] )?"#

    private static func wordMatches(of regex: NSRegularExpression, in text: String) -> [WordMatch] {
        let ns = text as NSString
        return overlappingMatches(of: regex, in: text).compactMap { match in
            var word = WordMatch(range: match.range, labels: [], times: [])
            for group in 1..<max(match.numberOfRanges, 1) where match.range(at: group).location != NSNotFound {
                if group % 2 == 1 { word.labels.append(match.range(at: group)) } else { word.times.append(match.range(at: group)) }
            }
            return word.times.allSatisfy { ChatTranscript.isTimePrefix(ns.substring(with: $0)) } ? word : nil
        }
    }

    static func overlappingMatches(of regex: NSRegularExpression, in text: String) -> [NSTextCheckingResult] {
        let units = Array(text.utf16), near = 2048, behind = 64
        var out: [NSTextCheckingResult] = [], start = 0, reach = near
        while start < units.count {
            let from = max(0, start - behind)
            var end = min(start + reach, units.count)
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end += 1 }
            var match: NSTextCheckingResult?, mayGoOn = true
            regex.enumerateMatches(
                in: String(decoding: units[from..<end], as: UTF16.self), options: [.withTransparentBounds, .withoutAnchoringBounds],
                range: NSRange(location: start - from, length: end - start)
            ) { found, flags, stop in
                (match, mayGoOn) = (found?.adjustingRanges(offset: from), flags.contains(.hitEnd))
                stop.pointee = true
            }
            if mayGoOn, end < units.count {
                reach *= 2
                continue
            }
            guard let match, match.range.length > 0 else { break }
            out.append(match)
            (start, reach) = (match.range.location + 1, near)
        }
        return out
    }

    static func wordMatches(in text: String, words: [String]) -> [WordMatch] {
        let found = wordRegexes(words).flatMap { wordMatches(of: $0, in: text) }
        guard found.contains(where: { !$0.labels.isEmpty }) else { return found }
        let repeated = Set(repeatedLabels(in: text))
        return found.filter { repeated.isSuperset(of: $0.labels) }
    }

    static func wordItems(in text: String, words: [String]) -> [Found] {
        merged(
            wordMatches(in: text, words: words).map { Found(kind: .item, range: $0.range) }.sorted { $0.range.location < $1.range.location }
        )
    }

    struct Marks {
        var labels: [NSRange], times: [NSRange]
        var all: [NSRange] { labels + times }
    }

    static func marks(in text: String, words: [String]) -> Marks {
        let found = originalMatches(in: text, words: words)
        let all = NSRange(location: 0, length: (text as NSString).length)
        let whole = found.filter { $0.range == all }.min { $0.marks.count < $1.marks.count }
        func outside(_ marks: [NSRange]) -> [NSRange] {
            marks.filter { mark in !found.contains { NSIntersectionRange($0.range, mark).length > 0 && !$0.marks.contains(mark) } }
        }
        return Marks(
            labels: outside(whole?.labels ?? labels(in: text).filter { $0.location > 0 }),
            times: outside(whole?.times ?? ChatTranscript.times(in: text)))
    }

    private static func originalMatches(in text: String, words: [String]) -> [WordMatch] {
        let folded = Folded(text), ns = text as NSString, foldedText = folded.text as NSString
        func written(_ marks: [NSRange]) -> [NSRange] {
            marks.filter { ns.substring(with: folded.original($0)) == foldedText.substring(with: $0) }.map(folded.original)
        }
        return wordRegexes(words).flatMap { wordMatches(of: $0, in: folded.text) }
            .map { WordMatch(range: folded.original($0.range), labels: written($0.labels), times: written($0.times)) }
    }

    static func without(_ marks: [NSRange], in text: String) -> String {
        let out = NSMutableString(string: text)
        for mark in marks.sorted(by: { $0.location > $1.location }) { out.deleteCharacters(in: mark) }
        return out as String
    }

    func replace(_ item: Found, in text: NSMutableString, with placeholder: String) {
        let matched = text.substring(with: item.range) as NSString
        let times = Self.marks(in: matched as String, words: settings.customWords).times
        let kept = times.reduce(into: placeholder) { out, time in
            guard Self.find(matched.substring(with: ChatTranscript.timeContent(time)), settings: settings).isEmpty else { return }
            let spaced = time.location > 0 && UnicodeScalar(matched.character(at: time.location - 1))?.properties.isWhitespace == true
            let before = spaced ? 1 : 0
            out += matched.substring(with: NSRange(location: time.location - before, length: time.length + before))
        }
        text.replaceCharacters(in: item.range, with: kept)
    }
}
