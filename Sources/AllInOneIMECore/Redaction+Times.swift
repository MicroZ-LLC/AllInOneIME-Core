import Foundation

extension Redaction {
    public static func find(_ text: String, settings: RedactionSettings) -> [Found] {
        let times = ChatTranscript.times(in: text)
        return times.isEmpty ? search(text, settings: settings) : search(text, around: times, settings: settings)
    }

    private static func search(_ text: String, around times: [NSRange], settings: RedactionSettings) -> [Found] {
        let ns = text as NSString
        var untimed = "", origins: [Int] = [], next = 0
        for time in times + [NSRange(location: ns.length, length: 0)] {
            untimed += ns.substring(with: NSRange(location: next, length: time.location - next))
            origins += next..<time.location
            next = NSMaxRange(time)
        }
        let spanning = search(untimed, settings: settings).map { item in
            let start = origins[item.range.location]
            return Found(kind: item.kind, range: NSRange(location: start, length: origins[NSMaxRange(item.range) - 1] + 1 - start))
        }
        return merged((search(text, settings: settings) + spanning).sorted { $0.range.location < $1.range.location })
    }

    static func withoutTimes(_ text: String) -> String {
        let out = NSMutableString(string: text)
        for time in ChatTranscript.times(in: text).reversed() { out.deleteCharacters(in: time) }
        return out as String
    }

    func replace(_ item: Found, in text: NSMutableString, with placeholder: String) {
        let matched = text.substring(with: item.range) as NSString
        let kept = ChatTranscript.times(in: matched as String).reduce(into: placeholder) { out, time in
            guard Self.find(matched.substring(with: ChatTranscript.timeContent(time)), settings: settings).isEmpty else { return }
            let spaced = time.location > 0 && UnicodeScalar(matched.character(at: time.location - 1))?.properties.isWhitespace == true
            let before = spaced ? 1 : 0
            out += matched.substring(with: NSRange(location: time.location - before, length: time.length + before))
        }
        text.replaceCharacters(in: item.range, with: kept)
    }
}
