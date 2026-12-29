import Foundation

public struct ScriptIdea: Codable, Equatable, Sendable {
    public static let longestText = 500

    public var wish: String
    public var typed: String
    public var wanted: String

    public init(wish: String, typed: String, wanted: String) {
        self.wish = wish
        self.typed = typed
        self.wanted = wanted
    }

    public enum Problem: Error, Equatable, InterfaceDescribedError {
        case empty
        case tooLong

        public var interfaceDescription: String? {
            switch self {
            case .empty:
                return tr("先写想要什么，再给一个例子", "Say what you want, then give one example")
            case .tooLong:
                return tr(
                    "每一格最多 \(ScriptIdea.longestText) 个字", "At most \(ScriptIdea.longestText) characters in each box")
            }
        }
    }

    public var problem: Problem? {
        let texts = [wish, typed, wanted].map(Self.trimmed)
        if texts.contains(where: \.isEmpty) { return .empty }
        return texts.contains(where: Self.isTooLong) ? .tooLong : nil
    }

    var readyToSend: ScriptIdea {
        ScriptIdea(wish: Self.cleaned(wish), typed: Self.cleaned(typed), wanted: Self.cleaned(wanted))
    }

    var typesLatin: Bool { typed.unicodeScalars.allSatisfy(\.isASCII) }

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func isTooLong(_ text: String) -> Bool { text.utf16.count > longestText }

    static func cleaned(_ text: String) -> String {
        let answer = AIConfig.droppingKeys(text)
        return trimmed(answer.dropped ? answer.text : text)
    }
}
