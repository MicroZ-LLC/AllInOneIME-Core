import Foundation

/// The one check of text as it leaves the core for an AI (plan row 28): what hiding sensitive information hides
/// (`Config.redaction`: the user's hidden words, keys, emails …) leaves as placeholders only, whichever way it goes, and
/// nothing leaves a password field. Each way out is a `Sink`, with its own remedy for what is hidden: a request to the
/// user's provider gets the values back in its answer (`Redaction.restore`); a coding agent started in Terminal or a
/// conversation handed on (a CLI, a web chat's address, the clipboard that goes with it) keeps the placeholders, since
/// nothing comes back here to put them back in. Not for the user's own stores (the questions remembered, `@note`): what
/// goes there is the user's to keep.
public enum Egress {
    public enum Sink: Sendable {
        /// A request to the user's AI provider (autocomplete's): placeholders, put back in the answer.
        case provider
        /// `@agent`, a custom terminal command, an agent in the background, an `@question` conversation handed on:
        /// placeholders that stay.
        case handOff
    }

    public enum Verdict: Sendable {
        /// Nothing to hide: the texts go as they are, byte for byte.
        case asIs
        /// The texts as they may go, with `count` values hidden in them as placeholders; `restore` puts them back in an
        /// answer (a provider's; nil for a hand-off, whose placeholders stay).
        case hidden([String], count: Int, restore: Redaction?)
        /// Nothing may go: secure input is on, or the field is a password field.
        case refused
        /// Nothing may go: the settings can't be read (their file doesn't parse, an edit under way), so what the user
        /// hides isn't known. Fail closed: the settings read in their place are the defaults, which hide nothing.
        case unreadable

        /// What goes of `texts` (those given to `check`): as they are, or hidden; nil when refused.
        public func sent(_ texts: [String]) -> [String]? {
            switch self {
            case .asIs: return texts
            case let .hidden(hidden, _, _): return hidden
            case .refused, .unreadable: return nil
            }
        }

        /// What puts the hidden values back in an answer (a provider's); nil where nothing was hidden, or for a hand-off.
        public var restore: Redaction? {
            if case let .hidden(_, _, restore) = self { return restore }
            return nil
        }

        /// How many values were hidden.
        public var hiddenCount: Int {
            if case let .hidden(_, count, _) = self { return count }
            return 0
        }
    }

    /// `texts` checked as they leave for `sink`, with `settings` the user's hiding (nil: the settings can't be read,
    /// `.unreadable`) and `secret` whether nothing may leave (secure input, a password field). Each text hides what it
    /// hides on its own, and what is found only with the texts read as one, a value that runs from one into the next (a
    /// phrase before the caret and after it), goes too, as its placeholder, with the text it starts in (`hide`). Hidden
    /// as for a provider's request (`Redaction.hide`), so in every form it finds there: escaped, full-width, split over
    /// lines.
    public static func check(_ texts: [String], to sink: Sink, settings: RedactionSettings?, secret: Bool = false) -> Verdict {
        if secret { return .refused }
        guard let settings else { return .unreadable }
        guard var redaction = Redaction(settings) else { return .asIs }
        let hidden = hide(texts, with: &redaction)
        guard !redaction.hidden.isEmpty else { return .asIs }
        return .hidden(hidden, count: redaction.count, restore: sink == .provider ? redaction : nil)
    }

    /// `check` for a follow-up that goes into one of our sessions' conversations (`handOffOnceEnded`): hidden by that
    /// session's own hiding (`ClaudeSessionManager.redacting`), which goes on from its earlier rounds: a value hidden
    /// there keeps its placeholder, a new one gets a number none had. A fresh `Redaction` would number from 1 again and
    /// give one placeholder two values in the agent's conversation. The count is this follow-up's own.
    static func check(_ texts: [String], settings: RedactionSettings?, secret: Bool = false,
                      session: ClaudeSessionManager) -> Verdict {
        if secret { return .refused }
        guard let settings else { return .unreadable }
        let done = session.redacting(settings) { (redaction: inout Redaction?) -> [String] in
            guard var own = redaction else { return texts }
            defer { redaction = own }
            return hide(texts, with: &own)
        }
        let hidden = done.redaction?.count ?? 0  // this follow-up's own, not the session's earlier values
        return hidden > 0 ? .hidden(done.result, count: hidden, restore: nil) : .asIs
    }

    /// `check` of the text `compose` puts together, the parts it hands `hide` (what a conversation handed on was about:
    /// the selection, the screenshot's text, the window's) hidden before it puts them together, then the whole, by one
    /// `Redaction` (one placeholder a value, one count): a value over two lines of a part is still found where the whole
    /// quotes the part ("> " before each line). As is (`.asIs`): `compose { $0 }`.
    public static func check(to sink: Sink, settings: RedactionSettings?, secret: Bool = false,
                             composing compose: (_ hide: (String) -> String) -> String) -> Verdict {
        if secret { return .refused }
        guard let settings else { return .unreadable }
        guard var redaction = Redaction(settings) else { return .asIs }
        let composed = compose { redaction.hide($0) }
        let hidden = redaction.hide(composed)
        guard !redaction.hidden.isEmpty else { return .asIs }
        return .hidden([hidden], count: redaction.count, restore: sink == .provider ? redaction : nil)
    }

    /// `texts` hidden by `redaction` (numbered across them): each as it is hidden on its own, and with them a value found
    /// only with the texts read as one, across where one ends, unless it would cut one a text hides on its own (a card
    /// number ending the line before the caret, the next line starting with digits: read as one, 17 digits and no card),
    /// in which case the shorter values across it are looked for again around what is kept. Such a value goes whole, as
    /// its placeholder, with the text it starts in.
    static func hide(_ texts: [String], with redaction: inout Redaction) -> [String] {
        guard texts.count > 1 else { return redaction.hide(texts) }
        let (settings, joined) = (redaction.settings, texts.joined() as NSString)
        var starts = [0]  // where each text starts in the texts read as one, and where they end
        for text in texts { starts.append(starts[starts.count - 1] + (text as NSString).length) }
        let own = zip(texts, starts).flatMap { text, start in
            Redaction.find(text, settings: settings).map { Redaction.Found(kind: $0.kind, range: NSRange(location: start + $0.range.location, length: $0.range.length)) }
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
        // One left out so may have kept a shorter one across from being found (of two that overlap, `find` keeps the
        // longer: "A B C" over "B C", "W A" hidden before the caret): found again with what is kept masked.
        if across.count < crossing.count {
            let masked = NSMutableString(string: joined as String)
            for item in own + across { masked.replaceCharacters(in: item.range, with: String(repeating: "\u{FFFC}", count: item.range.length)) }
            across += Redaction.find(masked as String, settings: settings).filter(crosses)
        }
        guard !across.isEmpty else { return redaction.hide(texts) }
        let found = (across + own.filter { mine in !across.contains { NSIntersectionRange($0.range, mine.range).length > 0 } })
            .sorted { $0.range.location < $1.range.location }
        // Each text up to where it ends, or to the end of the value across it.
        let ends = cuts.map { cut in found.first { $0.range.location < cut && NSMaxRange($0.range) > cut }.map { NSMaxRange($0.range) } ?? cut }
        let bounds = [0] + ends + [starts[starts.count - 1]]
        let parts = zip(bounds, bounds.dropFirst()).map { NSRange(location: $0, length: $1 - $0) }
        return redaction.hide(parts.map { PromptText(joined.substring(with: $0)) }, found: parts.map { part in
            found.filter { NSLocationInRange($0.range.location, part) }
                .map { Redaction.Found(kind: $0.kind, range: NSRange(location: $0.range.location - part.location, length: $0.range.length)) }
        })
    }

    /// `notice` (nil: none) with what was hidden said after it, as the panel says it of a provider's answer
    /// (`PanelRedaction.hiddenLine`), in `language`: "Opened Claude Code in Terminal · 1 item hidden from the AI".
    public static func told(_ notice: String?, hidden count: Int, language: String) -> String? {
        guard count > 0 else { return notice }
        let line = PanelRedaction.hiddenLine(count, language: language)
        guard let notice, !notice.isEmpty else { return line }
        return notice + " · " + line
    }

    /// What is said where nothing went because the settings can't be read (`Verdict.unreadable`), in `language`.
    public static func unreadable(language: String) -> String {
        InterfaceWords(language: language).tr("配置文件读不了，要对 AI 隐藏的内容藏不住：没有发出去",
                                              "The config file can't be read, so what you hide from the AI can't be hidden: nothing was sent")
    }

    /// What is said where a resumed Claude session's follow-up was not sent because the settings stopped being readable
    /// after the key: the text typed is gone, so it has to be typed again (`SessionTasks.resume`), in `language`.
    public static func unreadableFollowUp(language: String) -> String {
        InterfaceWords(language: language).tr("配置文件读不了，要对 AI 隐藏的内容藏不住：接着问的内容没有发出去，请重新输入",
                                              "The config file can't be read, so what you hide from the AI can't be hidden: your follow-up wasn't sent, type it again")
    }
}
