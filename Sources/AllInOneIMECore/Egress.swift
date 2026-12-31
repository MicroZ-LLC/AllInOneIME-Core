import Foundation

public enum Egress {
    public enum Sink: Sendable {
        case provider
        case handOff
        case handOffThatComesBack
    }

    public enum Verdict: Sendable {
        case asIs
        case hidden([String], count: Int, restore: Redaction?)
        case refused
        case unreadable

        public func sent(_ texts: [String]) -> [String]? {
            switch self {
            case .asIs: return texts
            case let .hidden(hidden, _, _): return hidden
            case .refused, .unreadable: return nil
            }
        }

        public var restore: Redaction? {
            if case let .hidden(_, _, restore) = self { return restore }
            return nil
        }

        public var hiddenCount: Int {
            if case let .hidden(_, count, _) = self { return count }
            return 0
        }
    }

    public static func check(_ texts: [String], to sink: Sink, settings: RedactionSettings?, secret: Bool = false) -> Verdict {
        if secret { return .refused }
        guard let settings else { return .unreadable }
        guard var redaction = Redaction(settings) else { return .asIs }
        let hidden = hide(texts, with: &redaction)
        guard !redaction.hidden.isEmpty else { return .asIs }
        return .hidden(hidden, count: redaction.count, restore: sink == .handOff ? nil : redaction)
    }

    static func check(
        _ texts: [String], settings: RedactionSettings?, secret: Bool = false,
        session: ClaudeSessionManager
    ) -> Verdict {
        if secret { return .refused }
        guard let settings else { return .unreadable }
        let done = session.redacting(settings) { (redaction: inout Redaction?) -> [String] in
            guard var own = redaction else { return texts }
            defer { redaction = own }
            return hide(texts, with: &own)
        }
        let hidden = done.redaction?.count ?? 0
        return hidden > 0 ? .hidden(done.result, count: hidden, restore: nil) : .asIs
    }

    public static func check(
        to sink: Sink, settings: RedactionSettings?, secret: Bool = false,
        composing compose: (_ hide: (String) -> String) -> String
    ) -> Verdict {
        if secret { return .refused }
        guard let settings else { return .unreadable }
        guard var redaction = Redaction(settings) else { return .asIs }
        let composed = compose { redaction.hide($0) }
        let hidden = redaction.hide(composed)
        guard !redaction.hidden.isEmpty else { return .asIs }
        return .hidden([hidden], count: redaction.count, restore: sink == .handOff ? nil : redaction)
    }

    static func hide(_ texts: [String], with redaction: inout Redaction) -> [String] {
        guard texts.count > 1 else { return redaction.hide(texts) }
        let (settings, joined) = (redaction.settings, texts.joined() as NSString)
        var starts = [0]
        for text in texts { starts.append(starts[starts.count - 1] + (text as NSString).length) }
        let own = zip(texts, starts).flatMap { text, start in
            Redaction.find(text, settings: settings).map {
                Redaction.Found(kind: $0.kind, range: NSRange(location: start + $0.range.location, length: $0.range.length))
            }
        }
        let cuts = starts.dropFirst().dropLast()
        func crosses(_ item: Redaction.Found) -> Bool { cuts.contains { item.range.location < $0 && NSMaxRange(item.range) > $0 } }
        let crossing = Redaction.find(joined as String, settings: settings).filter(crosses)
        var across = crossing.filter { item in
            own.allSatisfy {
                let common = NSIntersectionRange($0.range, item.range)
                return common.length == 0 || common == $0.range
            }
        }
        if across.count < crossing.count {
            let masked = NSMutableString(string: joined as String)
            for item in own + across {
                masked.replaceCharacters(in: item.range, with: String(repeating: "\u{FFFC}", count: item.range.length))
            }
            across += Redaction.find(masked as String, settings: settings).filter(crosses)
        }
        guard !across.isEmpty else { return redaction.hide(texts) }
        let found = (across + own.filter { mine in !across.contains { NSIntersectionRange($0.range, mine.range).length > 0 } })
            .sorted { $0.range.location < $1.range.location }
        let ends = cuts.map { cut in
            found.first { $0.range.location < cut && NSMaxRange($0.range) > cut }.map { NSMaxRange($0.range) } ?? cut
        }
        let bounds = [0] + ends + [starts[starts.count - 1]]
        let parts = zip(bounds, bounds.dropFirst()).map { NSRange(location: $0, length: $1 - $0) }
        return redaction.hide(
            parts.map { PromptText(joined.substring(with: $0)) },
            found: parts.map { part in
                found.filter { NSLocationInRange($0.range.location, part) }
                    .map {
                        Redaction.Found(kind: $0.kind, range: NSRange(location: $0.range.location - part.location, length: $0.range.length))
                    }
            })
    }

    public static func told(_ notice: String?, hidden count: Int, language: String) -> String? {
        guard count > 0 else { return notice }
        let line = PanelRedaction.hiddenLine(count, language: language)
        guard let notice, !notice.isEmpty else { return line }
        return notice + " · " + line
    }

    public static func unreadable(language: String) -> String {
        InterfaceWords(language: language).tr(
            "配置文件读不了，要对 AI 隐藏的内容藏不住：没有发出去",
            "The config file can't be read, so what you hide from the AI can't be hidden: nothing was sent")
    }

    public static func unreadableFollowUp(language: String) -> String {
        InterfaceWords(language: language).tr(
            "配置文件读不了，要对 AI 隐藏的内容藏不住：接着问的内容没有发出去，请重新输入",
            "The config file can't be read, so what you hide from the AI can't be hidden: your follow-up wasn't sent, type it again")
    }
}
