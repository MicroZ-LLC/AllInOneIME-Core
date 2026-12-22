import Foundation

public enum PasteCleaning {
    public enum Kind: Equatable, Sendable { case formatting, tracking }

    public struct Cleaned: Equatable, Sendable {
        public var text: String
        public var kind: Kind
    }

    public static func cleaned(_ text: String) -> Cleaned? { nil }

    public static func withoutMarkdown(_ text: String) -> String { text }

    public static func withoutTracking(_ text: String) -> String { text }

    static func isTracking(_ parameter: Substring) -> Bool { false }

    static func isCode(_ text: String) -> Bool { false }
}
