import Foundation

extension Redaction {
    public static func find(_ text: String, settings: RedactionSettings) -> [Found] {
        let times = ChatTranscript.times(in: text), labels = repeatedLabels(in: text)
        let starts = Set(labels.map(NSMaxRange)), leading = times.filter { starts.contains($0.location) }
        let joins = Set([times + labels, labels, leading + labels].map { $0.sorted { $0.location < $1.location } }).filter { !$0.isEmpty }
        guard !joins.isEmpty else { return search(text, settings: settings) }
        let spanning = joins.flatMap { search(text, around: $0, settings: settings) }
        return merged((search(text, settings: settings) + spanning).sorted { $0.range.location < $1.range.location })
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

    static func withoutMarks(_ text: String) -> String {
        let out = NSMutableString(string: text)
        let marks = ChatTranscript.times(in: text) + labels(in: text).filter { $0.location > 0 }
        for mark in marks.sorted(by: { $0.location > $1.location }) { out.deleteCharacters(in: mark) }
        return out as String
    }

    func replace(_ item: Found, in text: NSMutableString, with placeholder: String) {
        let matched = text.substring(with: item.range) as NSString
        let kept = ChatTranscript.times(in: matched as String).reduce(into: placeholder) { out, time in
            let content = matched.substring(with: ChatTranscript.timeContent(time))
            guard !settings.customWords.contains(where: { $0.localizedCaseInsensitiveContains("[" + content + "]") }),
                  Self.find(content, settings: settings).isEmpty else { return }
            let spaced = time.location > 0 && UnicodeScalar(matched.character(at: time.location - 1))?.properties.isWhitespace == true
            let before = spaced ? 1 : 0
            out += matched.substring(with: NSRange(location: time.location - before, length: time.length + before))
        }
        text.replaceCharacters(in: item.range, with: kept)
    }
}
