import Foundation

extension LearnedStore {
    public var spacesMixedText: Bool { contents.withLock { $0.mixedSpacing.on } }
    var mixedSpacingUnderWay: Bool { contents.withLock { $0.mixedSpacing.underWay } }

    @discardableResult
    public func mixedSpacing(_ seen: MixedSpacingTracker.Seen) -> MixedSpacingHabit.Change? {
        let (change, changed) = contents.withLock { contents -> (MixedSpacingHabit.Change?, Bool) in
            let before = contents.mixedSpacing
            var habit = before
            var change: MixedSpacingHabit.Change?
            switch seen {
            case .spacedByUser: change = habit.edge(spacedByUser: true)
            case .unspaced: change = habit.edge(spacedByUser: false)
            case .kept: habit.kept()
            case .refused: change = habit.refused()
            }
            contents.mixedSpacing = habit
            return (change, habit != before)
        }
        if changed { keepSoon() }
        return change
    }
}

extension LearnedItem.Kind {
    static let spacesMixedText = LearnedItem.Kind.pickedRows(count: 0)
}
