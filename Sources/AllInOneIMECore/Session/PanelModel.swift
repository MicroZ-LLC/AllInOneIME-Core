import Foundation

public struct PanelModel: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case candidate
            case original
            case translation
        }

        public var label: String
        public var text: String
        public var comment: String
        public var kind: Kind
        public var isComplete: Bool
        public var icon: IconToken?
        public var pickable: Bool
        public var choice: Int?
        public var saysWhy: Bool

        public var action: String?
        public var tag: Tag?
        public var commentDescribes: Bool
        public var lead: String?
        public var secondLine: String?
        public var chatLine: ChatLine?
        public var compact: Bool
        public var fullText: String?
        public var marks: RowMarks?
        public var previewsOriginal = false

        public struct Tag: Equatable, Sendable {
            public var text: String
            public var tint: String

            public init(text: String, tint: String = "") {
                self.text = text
                self.tint = tint
            }
        }

        public init(
            label: String, text: String, comment: String = "", kind: Kind, isComplete: Bool = true,
            icon: IconToken? = nil, pickable: Bool = true, choice: Int? = nil, action: String? = nil, tag: Tag? = nil,
            commentDescribes: Bool = false, lead: String? = nil, secondLine: String? = nil, saysWhy: Bool = false,
            chatLine: ChatLine? = nil, compact: Bool = false, fullText: String? = nil
        ) {
            self.label = label
            self.text = text
            self.comment = comment
            self.kind = kind
            self.isComplete = isComplete
            self.icon = icon
            self.pickable = pickable
            self.choice = choice
            self.action = action
            self.tag = tag
            self.commentDescribes = commentDescribes
            self.lead = lead
            self.secondLine = secondLine
            self.saysWhy = saysWhy
            self.chatLine = chatLine
            self.compact = compact
            self.fullText = fullText
        }
    }

    public struct Hint: Equatable, Sendable {
        public var key: String
        public var text: String

        public init(_ key: String, _ text: String) {
            self.key = key
            self.text = text
        }
    }

    public enum Status: Equatable, Sendable {
        case none
        case loading(String)
        case hint(String)
        case list(String, items: [String])
        case error(String)
    }

    public enum StatusIcon: String, CaseIterable, Sendable {
        case listening
        case recognizing
    }

    public struct Input: Equatable, Sendable {
        public var prompt: String
        public var text: String
        public var caret: Int?
        public var selection: Range<Int>?

        public init(prompt: String = "", text: String, caret: Int?, selection: Range<Int>? = nil) {
            self.prompt = prompt
            self.text = text
            self.caret = caret
            self.selection = selection
        }
    }

    public struct Handoff: Equatable, Sendable {
        public struct Choice: Equatable, Sendable {
            public var shortcut: String
            public var name: String

            public init(shortcut: String, name: String) {
                self.shortcut = shortcut
                self.name = name
            }
        }

        public var title: String
        public var choices: [Choice]

        public init(title: String, choices: [Choice]) {
            self.title = title
            self.choices = choices
        }
    }

    public struct Chip: Equatable, Sendable {
        public var source: String
        public var target: String

        public init(source: String, target: String) {
            self.source = source
            self.target = target
        }

        public init(_ chip: TranslateMode.Chip, language: String) {
            let t = InterfaceWords(language: language)
            if t.chinese {
                self.init(source: t.chineseOnly(chip.sourceText), target: t.chineseOnly(chip.targetText))
            } else {
                self.init(source: chip.sourceTag, target: chip.targetTag)
            }
        }
    }

    public enum ChipPart: Equatable, Sendable {
        case source, target
    }

    public var rows: [Row]
    public var highlighted: Int?
    public var status: Status
    public var statusIcon: StatusIcon?
    public var input: Input?
    public var handoff: Handoff?
    public var header: [String]
    public var candidates: String?
    public var candidatesHighlighted: Int
    public var footer: String
    public var detail: String?
    public var hints: [Hint]
    public var note: String?
    public var candidatesHint: Hint?
    public var pending: Int
    public var numberedRowsComing = false
    public var horizontal: Bool
    public var transcript: Bool
    public var chat: Chat?
    public var chip: Chip?
    public var said: String? = nil

    public func saidNow(after old: PanelModel) -> String? { said == old.said ? nil : said }
    public var showsSettings = false
    public var lines: [Range<Int>] = []
    public var line: Int?
    public var detailHint: Hint? { detail?.hasPrefix("↓ ") == true ? detail.map { Hint("↓", String($0.dropFirst(2))) } : nil }
    public var keepsWidth = false
    public var picksWords = false
    private var beside: [PanelModel] = []
    public var commandPanel: PanelModel? {
        get { beside.first }
        set { beside = newValue.map { [$0] } ?? [] }
    }
    private var foldedPanel: [PanelModel] = []
    public var folded: PanelModel? {
        get { foldedPanel.first }
        set { foldedPanel = newValue.map { [$0] } ?? [] }
    }
    public var shown: PanelModel { folded ?? self }

    public init(
        rows: [Row] = [], highlighted: Int? = nil, status: Status = .none, statusIcon: StatusIcon? = nil, input: Input? = nil,
        handoff: Handoff? = nil, header: [String] = [], candidates: String? = nil, footer: String = "", detail: String? = nil,
        horizontal: Bool = false, transcript: Bool = false, chip: Chip? = nil, hints: [Hint] = [], note: String? = nil,
        candidatesHint: Hint? = nil, pending: Int = 0, candidatesHighlighted: Int = 0
    ) {
        self.rows = rows
        self.highlighted = highlighted
        self.status = status
        self.statusIcon = statusIcon
        self.input = input
        self.handoff = handoff
        self.header = header
        self.candidates = candidates
        self.candidatesHighlighted = candidatesHighlighted
        self.footer = footer
        self.detail = detail
        self.horizontal = horizontal
        self.transcript = transcript
        self.chip = chip
        self.hints = hints
        self.note = note
        self.candidatesHint = candidatesHint
        self.pending = pending
    }

    public static func notice(_ text: String) -> PanelModel { PanelModel(status: .hint(text)) }
}

extension PanelModel {
    public var footerHints: (note: String?, hints: [Hint]) {
        if !hints.isEmpty || note != nil { return (note, hints) }
        var note: String?
        let waiting = isWaiting
        var parts: [(hint: Hint, escape: Bool)] = []
        for (index, part) in footer.components(separatedBy: " · ").enumerated() {
            let words = part.split(separator: " ", omittingEmptySubsequences: true)
            guard let first = words.first else { continue }
            guard Self.isKey(first) else {
                if index == 0, part.hasSuffix("…") { note = waiting ? nil : part } else { parts.append((Hint("", part), false)) }
                continue
            }
            var keys = [first], rest = words.dropFirst()
            if first == "←", rest.first == "→" {
                keys = ["← →"]
                rest = rest.dropFirst()
            }
            while rest.count >= 2, ["/", "或", "or"].contains(rest[rest.startIndex]), Self.isKey(rest[rest.startIndex + 1]) {
                keys.append(rest[rest.startIndex + 1])
                rest = rest.dropFirst(2)
            }
            guard !keys.contains(where: { $0.contains("↑") || $0.contains("↓") || $0.allSatisfy { $0.isNumber || $0 == "–" || $0 == "-" } })
            else { continue }
            let key = keys.first { ["⏎", "↩", "Enter", "Return"].contains($0) } ?? (keys.contains("Esc") ? "Esc" : keys[0])
            parts.append((Hint(String(key), rest.joined(separator: " ")), key == "Esc"))
        }
        guard parts.contains(where: { !$0.hint.key.isEmpty }) else { return (nil, []) }
        if parts.filter({ !$0.escape && !$0.hint.key.isEmpty }).count >= 3 { parts.removeAll { $0.escape } }
        while parts.count > 3, parts.contains(where: \.escape), let words = parts.lastIndex(where: { $0.hint.key.isEmpty }) {
            parts.remove(at: words)
        }
        return (note, parts.prefix(3).map(\.hint))
    }

    func withEscape(_ hints: [Hint]) -> [Hint] {
        guard !hints.isEmpty, hints.count < 3, !hints.contains(where: { $0.key == "Esc" }),
            let part = footer.components(separatedBy: " · ").first(where: { $0.hasPrefix("Esc ") })
        else { return hints }
        return hints + [Hint("Esc", String(part.dropFirst(4)))]
    }

    public var spokenFooter: String {
        guard isWaiting else { return footer }
        let parts = footer.components(separatedBy: " · ")
        guard let first = parts.first, first.hasSuffix("…"), let leading = first.split(separator: " ").first,
            !Self.isKey(leading)
        else { return footer }
        return parts.dropFirst().joined(separator: " · ")
    }

    static let keyNames: Set<Substring> = ["Esc", "Tab", "Enter", "Return", "Space", "空格", "Backspace", "Delete", "Del"]

    static func isKey(_ word: Substring) -> Bool {
        guard let first = word.unicodeScalars.first else { return false }
        if "⌘⌥⇧⌃⏎↩⌫⌦⇥⎋→←↑↓".unicodeScalars.contains(first) { return true }
        if keyNames.contains(word) || translatedKeyNames.contains(word) { return true }
        if let plus = word.firstIndex(of: "+"), ["Ctrl", "Shift", "Alt", "Win"].contains(word[..<plus]) { return true }
        return word.first?.isNumber == true && word.allSatisfy { $0.isNumber || $0 == "–" || $0 == "-" }
    }
}

extension PanelModel.Input {
    public var line: String {
        prompt + (caret.map { String(text.prefix($0)) + "▏" + String(text.dropFirst($0)) } ?? text)
    }

    public func boundary(atDrawn offset: Int) -> Int {
        let mark = "▏".utf16.count, widths = text.map(\.utf16.count)
        var left = prompt.utf16.count
        var nearest = (boundary: 0, distance: Int.max)
        for k in 0...widths.count {
            if k > 0 { left += (caret == k - 1 ? mark : 0) + widths[k - 1] }
            let right = left + (caret == k ? mark : 0)
            let distance = offset < left ? left - offset : max(offset - right, 0)
            if distance < nearest.distance { nearest = (k, distance) }
        }
        return nearest.boundary
    }
}

extension PanelModel {
    public var withoutKeyHints: PanelModel {
        var model = self
        model.note = footerHints.note
        if detailHint != nil { model.detail = nil }
        (model.footer, model.hints, model.candidatesHint) = ("", [], nil)
        model.folded = folded?.withoutKeyHints
        return model
    }
}

extension PanelModel {
    public var inputLine: String? { input?.line }

    public var inputText: String? {
        var lines: [String] = []
        if let handoff {
            let labels = handoff.choices.map { $0.shortcut.isEmpty ? $0.name : $0.shortcut + " " + $0.name }
            let perLine = labels.count <= 4 ? 4 : 3
            lines.append(handoff.title)
            lines.append(
                stride(from: 0, to: labels.count, by: perLine)
                    .map { labels[$0..<min($0 + perLine, labels.count)].joined(separator: "   ") }.joined(separator: "\n"))
        }
        if let inputLine { lines.append(inputLine) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    public var headerText: String? { header.isEmpty ? nil : header.joined(separator: "\n") }

    public var isWaiting: Bool {
        if case .loading = status { return true }
        return false
    }

    public var statusText: String? {
        switch status {
        case .none: return nil
        case let .loading(text), let .hint(text), let .error(text): return text
        case let .list(title, items): return title + "\n" + items.map { "· " + $0 }.joined(separator: "\n")
        }
    }
}
