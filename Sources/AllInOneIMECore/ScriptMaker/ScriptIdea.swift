import Foundation

public struct ScriptIdea: Codable, Equatable, Sendable {
    public static let longestText = 500

    public var wish: String
    public var typed: String
    public var wanted: String
    public var checks: [ScriptCheck]?

    public init(wish: String, typed: String, wanted: String, checks: [ScriptCheck]? = nil) {
        self.wish = wish
        self.typed = typed
        self.wanted = wanted
        self.checks = checks
    }

    public enum Problem: Error, Equatable, InterfaceDescribedError {
        case empty
        case tooLong
        case tooManyChecks

        public var interfaceDescription: String? {
            switch self {
            case .empty:
                return tr("先写想要什么，再给一个例子", "Say what you want, then give one example")
            case .tooLong:
                return tr(
                    "每一格最多 \(ScriptIdea.longestText) 个字", "At most \(ScriptIdea.longestText) characters in each box")
            case .tooManyChecks:
                return tr(
                    "定下的例子太多或太长：最多 \(ScriptCheck.most) 个，一共 \(ScriptCheck.longestTogether) 个字",
                    "Too many or too long examples: at most \(ScriptCheck.most), \(ScriptCheck.longestTogether) characters in all")
            }
        }
    }

    public var problem: Problem? {
        let texts = [wish, typed, wanted].map(Self.trimmed)
        if texts.contains(where: \.isEmpty) { return .empty }
        return texts.contains(where: Self.isTooLong) ? .tooLong : nil
    }

    var trimmed: ScriptIdea {
        ScriptIdea(wish: Self.trimmed(wish), typed: Self.trimmed(typed), wanted: Self.trimmed(wanted), checks: checks)
    }

    var typesLatin: Bool { typed.unicodeScalars.allSatisfy(\.isASCII) }

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func isTooLong(_ text: String) -> Bool { text.utf16.count > longestText }
}
