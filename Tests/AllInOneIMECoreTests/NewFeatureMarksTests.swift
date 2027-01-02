import Foundation
import Testing

@testable import AllInOneIMECore

struct NewFeatureMarksTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func anUpdateMarksWhatIsNewUntilItIsLookedAt() {
        var marks = NewFeatureMarks()
        marks.start(["a", "b"], freshInstall: false, at: now)
        #expect(marks.marked(at: now) == ["a", "b"])
        marks.settle("a")
        marks.start(["a", "b"], freshInstall: false, at: now.addingTimeInterval(60))
        #expect(marks.marked(at: now.addingTimeInterval(60)) == ["b"])
    }

    @Test func aFreshInstallMarksNothingAndALaterUpdateOnlyWhatItBrings() {
        var marks = NewFeatureMarks()
        marks.start(["a"], freshInstall: true, at: now)
        #expect(marks.marked(at: now).isEmpty)
        marks.start(["b", "a"], freshInstall: false, at: now)
        #expect(marks.marked(at: now) == ["b"])
    }

    @Test func atMostThreeAreMarkedAtOnceAndTheRestNever() {
        var marks = NewFeatureMarks()
        for _ in 1...2 { marks.start(["a", "b", "c", "d", "e"], freshInstall: false, at: now) }
        #expect(marks.marked(at: now) == ["a", "b", "c"])
    }

    @Test func aMarkEndsByItselfAfterTwoWeeks() {
        var marks = NewFeatureMarks()
        marks.start(["a"], freshInstall: false, at: now)
        let end = now.addingTimeInterval(NewFeatureMarks.lifetime)
        #expect(marks.marked(at: end.addingTimeInterval(-1)) == ["a"])
        #expect(marks.marked(at: end).isEmpty)
        marks.start(["a"], freshInstall: false, at: end)
        #expect(marks.marked(at: end).isEmpty)
    }
}
