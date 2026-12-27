import Foundation

public enum NotesFormat {
    public static func html(_ text: String) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let chars = Array(line)
            var out = ""
            for (i, c) in chars.enumerated() {
                switch c {
                case "&": out += "&amp;"
                case "<": out += "&lt;"
                case ">": out += "&gt;"
                case "\"": out += "&quot;"
                case " ":
                    let alone = i > 0 && i < chars.count - 1 && chars[i - 1] != " " && chars[i + 1] != " "
                    out += alone ? " " : "&nbsp;"
                default: out.append(c)
                }
            }
            return "<div>" + (out.isEmpty ? "<br>" : out) + "</div>"
        }.joined()
    }

    public static func title(of text: String, limit: Int = 80) -> String {
        let line =
            text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return String(line.prefix(limit))
    }

    public struct Entry: Equatable, Sendable {
        public let id: String
        public let title: String
        public let modified: Date

        public init(id: String, title: String, modified: Date) {
            self.id = id
            self.title = title
            self.modified = modified
        }
    }
}
