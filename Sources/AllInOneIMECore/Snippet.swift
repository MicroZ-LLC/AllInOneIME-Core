import Foundation

public struct SnippetTemplate: Hashable, Sendable {
    public enum Part: Hashable, Sendable {
        case text(String)
        case input
        case field(Int)
        case clipboard
        case selection
        case date(String?)
        case time(String?)
        case cursor
    }

    public enum Need: Hashable, Sendable {
        case input
        case fields
        case clipboard
        case selection
    }

    public var parts: [Part]
    public var needs: Set<Need>
    public var fieldLabels: [String]

    public var cursorCount: Int { parts.filter { $0 == .cursor }.count }

    public var canBeInner: Bool { needs.isDisjoint(with: [.clipboard, .selection, .fields]) }

    public var needsTyping: Bool { needs.contains(.input) || needs.contains(.fields) }

    public static let defaultDate = "yyyy-MM-dd"
    public static let defaultTime = "HH:mm"

    public static func parse(_ text: String) -> SnippetTemplate {
        var parts: [Part] = []
        var needs = Set<Need>()
        var labels: [String] = []
        var literal = ""
        func flush() {
            if !literal.isEmpty { parts.append(.text(literal)) }
            literal = ""
        }
        func add(_ part: Part) {
            flush()
            parts.append(part)
        }
        let chars = Array(text)
        var open = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "{", i + 1 < chars.count, chars[i + 1] == "{" {
                literal.append("{")
                open += 1
                i += 2
                continue
            }
            if c == "}", open > 0, i + 1 < chars.count, chars[i + 1] == "}" {
                literal.append("}")
                open -= 1
                i += 2
                continue
            }
            if c == "{", let close = chars[(i + 1)...].firstIndex(where: { $0 == "}" || $0 == "{" || $0.isNewline }),
                chars[close] == "}", let part = placeholder(String(chars[(i + 1)..<close]), labels: &labels)
            {
                add(part)
                switch part {
                case .input: needs.insert(.input)
                case .field: needs.insert(.fields)
                case .clipboard: needs.insert(.clipboard)
                case .selection: needs.insert(.selection)
                case .text, .date, .time, .cursor: break
                }
                i = close + 1
                continue
            }
            literal.append(c)
            i += 1
        }
        flush()
        return SnippetTemplate(parts: parts, needs: needs, fieldLabels: labels)
    }

    private static func placeholder(_ token: String, labels: inout [String]) -> Part? {
        switch token {
        case "input": return .input
        case "clipboard": return .clipboard
        case "selection": return .selection
        case "date": return .date(nil)
        case "time": return .time(nil)
        case "cursor": return .cursor
        default: break
        }
        for (prefix, make) in [("date:", Part.date), ("time:", Part.time), ("date：", Part.date), ("time：", Part.time)]
        where token.hasPrefix(prefix) {
            let pattern = String(token.dropFirst(prefix.count))
            return pattern.trimmingCharacters(in: .whitespaces).isEmpty ? nil : make(pattern)
        }
        guard token.hasSuffix("?") || token.hasSuffix("？") else { return nil }
        let label = token.dropLast().trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, !label.contains("?"), !label.contains("？") else { return nil }
        if let index = labels.firstIndex(of: label) { return .field(index) }
        labels.append(label)
        return .field(labels.count - 1)
    }

    public func render(_ values: SnippetValues) -> SnippetRender {
        var before = ""
        var after: String?
        var formatted: [String: String] = [:]
        func date(_ pattern: String?, fallback: String) -> String {
            let key = pattern.map { "+" + $0 } ?? fallback
            if let known = formatted[key] { return known }
            let text = Self.format(values, pattern: pattern ?? fallback, custom: pattern != nil)
            formatted[key] = text
            return text
        }
        func append(_ piece: String) {
            if after != nil { after! += piece } else { before += piece }
        }
        for part in parts {
            switch part {
            case let .text(literal): append(literal)
            case .input: append(values.input)
            case let .field(index): append(index < values.fields.count ? values.fields[index] : "")
            case .clipboard: append(values.clipboard)
            case .selection: append(values.selection)
            case let .date(pattern): append(date(pattern, fallback: Self.defaultDate))
            case let .time(pattern): append(date(pattern, fallback: Self.defaultTime))
            case .cursor: if after == nil { after = "" }
            }
        }
        func lines(_ text: String) -> String { text.replacingOccurrences(of: "\r\n", with: "\n") }
        let text = lines(before + (after ?? ""))
        return SnippetRender(text: text, caretBack: after.map { min(lines($0).utf16.count, text.utf16.count) })
    }

    private static func format(_ values: SnippetValues, pattern: String, custom: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = custom ? values.locale : Locale(identifier: "en_US_POSIX")
        if !custom { formatter.calendar = Calendar(identifier: .gregorian) }
        formatter.timeZone = values.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: values.now)
    }

    public func preview(_ values: SnippetValues) -> String {
        let shown = SnippetTemplate(
            parts: parts.map { part in
                switch part {
                case .clipboard: return .text("{clipboard}")
                case let .field(index) where index >= values.fields.count || values.fields[index].isEmpty:
                    return .text("{" + fieldLabels[index] + "?}")
                default: return part
                }
            }, needs: needs, fieldLabels: fieldLabels)
        return shown.render(values).text
    }
}

public struct SnippetValues: Equatable, Sendable {
    public var input: String
    public var fields: [String]
    public var clipboard: String
    public var selection: String
    public var now: Date
    public var timeZone: TimeZone
    public var locale: Locale

    public init(
        input: String = "", fields: [String] = [], clipboard: String = "", selection: String = "", now: Date = Platform.current.clock.now,
        timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = Locale(identifier: "en_US_POSIX")
    ) {
        self.input = input
        self.fields = fields
        self.clipboard = clipboard
        self.selection = selection
        self.now = now
        self.timeZone = timeZone
        self.locale = locale
    }
}

public struct SnippetRender: Equatable, Sendable {
    public var text: String
    public var caretBack: Int?

    public init(text: String, caretBack: Int? = nil) {
        self.text = text
        self.caretBack = caretBack
    }
}

extension SnippetTemplate {
    public static func expandInner(
        _ text: String, commands: [Command], values: SnippetValues,
        trigger: Character = "@"
    ) -> String {
        let snippets = commands.filter { $0.kind == .snippet }
        guard !snippets.isEmpty, text.contains(trigger) else { return text }
        return CommandPlan.make(text, commands: snippets, trigger: trigger).fillingSnippets(values).plan.input(outputs: [])
    }
}

extension CommandPlan {
    public func fillingSnippets(_ values: SnippetValues) -> (plan: CommandPlan, used: [Command]) {
        var parts: [Part] = []
        var steps: [Inner] = []
        var used: [Command] = []
        func text(_ piece: String) {
            guard !piece.isEmpty else { return }
            if case let .text(last)? = parts.last { parts[parts.count - 1] = .text(last + piece) } else { parts.append(.text(piece)) }
        }
        for part in self.parts {
            switch part {
            case let .text(piece): text(piece)
            case let .inner(index):
                guard index < inner.count else { continue }
                let step = inner[index]
                if step.command.kind == .snippet {
                    var filled = values
                    filled.input = step.argument
                    text(step.command.snippet?.render(filled).text ?? "")
                    used.append(step.command)
                } else {
                    parts.append(.inner(steps.count))
                    steps.append(step)
                }
            }
        }
        return (CommandPlan(parts: parts, inner: steps), used)
    }
}
