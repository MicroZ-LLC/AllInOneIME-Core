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

        /// What goes of `texts` (those given to `check`): as they are, or hidden; nil when refused.
        public func sent(_ texts: [String]) -> [String]? {
            switch self {
            case .asIs: return texts
            case let .hidden(hidden, _, _): return hidden
            case .refused: return nil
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

    /// `texts` checked as they leave for `sink`, with `settings` the user's hiding and `secret` whether nothing may leave
    /// (secure input, a password field). The texts are read as one text, then cut back where each ended: a value that
    /// runs from one into the next (a phrase before the caret and after it) is found, and goes, as its placeholder, with
    /// the text it starts in. Hidden as for a provider's request (`Redaction.hide`), so in every form it finds there:
    /// escaped, full-width, split over lines.
    public static func check(_ texts: [String], to sink: Sink, settings: RedactionSettings, secret: Bool = false) -> Verdict {
        if secret { return .refused }
        guard var redaction = Redaction(settings) else { return .asIs }
        let hidden = hide(texts, with: &redaction)
        guard !redaction.hidden.isEmpty else { return .asIs }
        return .hidden(hidden, count: redaction.count, restore: sink == .provider ? redaction : nil)
    }

    /// `texts` hidden as one text by `redaction` (numbered across them), then cut back at their ends.
    static func hide(_ texts: [String], with redaction: inout Redaction) -> [String] {
        guard texts.count > 1 else { return texts.map { redaction.hide($0) } }
        let joined = texts.joined()
        let ns = joined as NSString
        let found = Redaction.find(joined, settings: redaction.settings)
        let sent = redaction.hide(joined) as NSString
        // Where each text ended, in the joined text and in what is sent: moved by what each value before it changed.
        var ends: [Int] = []
        for text in texts.dropLast() { ends.append((ends.last ?? 0) + (text as NSString).length) }
        let cuts = ends.map { end -> Int in
            var shift = 0
            for item in found where item.range.location < end {
                let value = Redaction.canonicalValue(item, ns: ns, customWords: redaction.settings.customWords)
                let length = (redaction.hidden.first { $0.value == value }?.placeholder as NSString?)?.length ?? item.range.length
                // A value across the end goes whole with the text it starts in.
                if NSMaxRange(item.range) > end { return item.range.location + shift + length }
                shift += length - item.range.length
            }
            return end + shift
        }
        let bounds = [0] + cuts + [sent.length]
        return zip(bounds, bounds.dropFirst()).map { sent.substring(with: NSRange(location: $0, length: $1 - $0)) }
    }

    /// `notice` (nil: none) with what was hidden said after it, as the panel says it of a provider's answer
    /// (`PanelRedaction.hiddenLine`), in `language`: "Opened Claude Code in Terminal · 1 item hidden from the AI".
    public static func told(_ notice: String?, hidden count: Int, language: String) -> String? {
        guard count > 0 else { return notice }
        let line = PanelRedaction.hiddenLine(count, language: language)
        guard let notice, !notice.isEmpty else { return line }
        return notice + " · " + line
    }
}
