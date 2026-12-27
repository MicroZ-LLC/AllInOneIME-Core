import Foundation

struct ReminderPattern: Sendable {
    struct Found {
        let range: Range<String.Index>
        let groups: [String: String]

        subscript(name: String) -> String? { groups[name] }
    }

    private let regex: NSRegularExpression?
    private let names: [String]

    init(_ pattern: String, groups names: [String]) {
        regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        self.names = names
    }

    func all(in text: String) -> [Found] {
        guard let regex else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            var groups: [String: String] = [:]
            for name in names {
                if let written = Range(match.range(withName: name), in: text) { groups[name] = String(text[written]) }
            }
            return Found(range: range, groups: groups)
        }
    }
}
