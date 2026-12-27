import Foundation

extension PanelModel {
    public struct Chat: Equatable, Sendable {
        public var title: String
        public var current: Int
        public var earlier: String?
        public var inserts: Int?
        public var insertKey: String
        public var placeholder: String
        public var selection: ChatTextSelection?
        public var continueButton: ContinueButton?

        public init(
            title: String, current: Int, earlier: String? = nil, inserts: Int? = nil, insertKey: String = "⇧⏎",
            placeholder: String = "", selection: ChatTextSelection? = nil, continueButton: ContinueButton? = nil
        ) {
            self.title = title
            self.current = current
            self.earlier = earlier
            self.inserts = inserts
            self.insertKey = insertKey
            self.placeholder = placeholder
            self.selection = selection
            self.continueButton = continueButton
        }

        public struct ContinueButton: Equatable, Sendable {
            public var label: String
            public var accessibilityLabel: String
            public var hint: String

            public init(label: String, accessibilityLabel: String, hint: String) {
                self.label = label
                self.accessibilityLabel = accessibilityLabel
                self.hint = hint
            }
        }
    }

    public enum ChatLine: Equatable, Sendable {
        case question(badge: String, prefix: String, round: String?)
        case answer(badge: String, prefix: String)
        case version
    }
}

extension PanelModel.Row {
    public var said: String {
        switch chatLine {
        case let .question(_, prefix, _)?, let .answer(_, prefix)?:
            return text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text
        case .version?, nil:
            return text
        }
    }

    public var roundName: String? {
        if case let .question(_, _, round)? = chatLine { return round }
        return nil
    }
}

extension PanelModel.Row {
    public func copiedText(_ range: Range<Int>) -> String? {
        let characters = Array(said)
        guard range.lowerBound >= 0, range.upperBound <= characters.count else { return nil }
        guard compact else { return String(characters[range]) }
        var pieces = characters.map { String($0) }
        for index in characters.indices.dropFirst().dropLast()
        where characters[index] == "↵" && characters[index - 1] == " " && characters[index + 1] == " " {
            (pieces[index - 1], pieces[index], pieces[index + 1]) = ("", "\n", "")
        }
        return range.map { pieces[$0] }.joined()
    }
}
