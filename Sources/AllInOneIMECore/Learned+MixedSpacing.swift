import Foundation

extension LearnedStore {
    public var spacesMixedText: Bool { false }

    @discardableResult
    public func mixedSpacing(_ seen: MixedSpacingTracker.Seen) -> MixedSpacingHabit.Change? { nil }
}
