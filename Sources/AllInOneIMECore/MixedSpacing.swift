import Foundation

public enum MixedSpacing {
    public struct Piece: Equatable, Sendable {
        public var text: String
        public var picked: Bool

        public init(_ text: String, picked: Bool = true) {
            (self.text, self.picked) = (text, picked)
        }
    }

    public static func isEnglishCandidate(_ text: String) -> Bool { false }

    public static func isEdge(before: String?, afterEnglishPick: Bool, picked: String) -> Bool { false }

    public static func joined(_ pieces: [Piece], after start: String? = "") -> String { "" }
}

public struct MixedSpacingHabit: Codable, Equatable, Sendable {
    public enum Change: Equatable, Sendable { case started, stopped }

    public static let toStart = 3
    public static let toStop = 2

    public private(set) var on: Bool

    public init() { on = false }

    public mutating func edge(spacedByUser: Bool) -> Change? { nil }

    public mutating func kept() {}

    public mutating func refused() -> Change? { nil }
}
