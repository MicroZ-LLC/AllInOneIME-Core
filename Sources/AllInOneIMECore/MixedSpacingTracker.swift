import Foundation

public struct MixedSpacingTracker: Equatable, Sendable {
    public enum Seen: Equatable, Sendable { case spacedByUser, unspaced, kept, refused }

    public private(set) var afterEnglishPick = false
    public private(set) var refusedHere = false

    public init() {}

    public mutating func put(_ text: String, picked: Bool, spaceAdded: Bool, before: String?) -> Seen? { nil }

    public mutating func backspace() {}

    public mutating func moved() {}
}
