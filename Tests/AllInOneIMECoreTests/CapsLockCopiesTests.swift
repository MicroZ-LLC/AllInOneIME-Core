import Foundation
import Testing
@testable import AllInOneIMECore

struct CapsLockCopiesTests {
    private func copy(_ copies: inout CapsLockCopies, saysOn: Bool, lockOn: Bool, at time: TimeInterval,
                      now: TimeInterval) -> Bool {
        copies.isCopy(saysOn: saysOn, lockOn: lockOn, timestamp: time, now: now)
    }

    private func press(_ copies: inout CapsLockCopies, at time: TimeInterval) -> Bool {
        copies.isCopy(saysOn: true, lockOn: true, timestamp: time, now: time + 0.0003)
    }

    @Test func aPressIsNoCopy() {
        var copies = CapsLockCopies()
        #expect(!press(&copies, at: 100))
    }

    @Test func theCopyWithATimeOfItsOwnIsOne() {
        var copies = CapsLockCopies()
        #expect(!press(&copies, at: 302272.159827))
        #expect(copy(&copies, saysOn: true, lockOn: false, at: 302272.194094, now: 302272.199946))
        #expect(!copy(&copies, saysOn: false, lockOn: false, at: 302272.228360, now: 302272.228623))
        #expect(!copy(&copies, saysOn: false, lockOn: false, at: 302272.230650, now: 302272.230843))
    }

    @Test func theCopyAfterTheLockWentOffIsOne() {
        var copies = CapsLockCopies()
        #expect(!press(&copies, at: 302388.123896))
        #expect(!copy(&copies, saysOn: false, lockOn: false, at: 302388.196863, now: 302388.197))
        #expect(copy(&copies, saysOn: true, lockOn: false, at: 302388.203162, now: 302388.2035))
    }

    @Test func pressesInARowEachArePresses() {
        var copies = CapsLockCopies()
        var time: TimeInterval = 50
        for gap in [0.05, 0.05, 0.3, 1, 0.05, 2, 0.1] {
            time += gap
            #expect(!press(&copies, at: time), "a press \(gap) s after the last")
            #expect(!copy(&copies, saysOn: false, lockOn: false, at: time + 0.01, now: time + 0.0101))
        }
    }

    @Test func aPressHandledLateStillHasItsCopyKnown() {
        var copies = CapsLockCopies()
        #expect(!copy(&copies, saysOn: true, lockOn: true, at: 100.000, now: 100.050))
        #expect(copy(&copies, saysOn: true, lockOn: false, at: 100.034, now: 100.060))
    }

    @Test func latePressesInARowEachArePresses() {
        var copies = CapsLockCopies()
        #expect(!copy(&copies, saysOn: true, lockOn: true, at: 200.000, now: 200.050))
        #expect(!copy(&copies, saysOn: true, lockOn: true, at: 200.060, now: 200.110))
    }

    @Test func aPressThatKeepingTheLockOffCaughtFirstIsNoCopy() {
        var copies = CapsLockCopies()
        #expect(!press(&copies, at: 10))
        copies.lockSeenOn(at: 10.208)
        #expect(!copy(&copies, saysOn: true, lockOn: false, at: 10.2, now: 10.21))
    }

    @Test func withTheLockNeverSeenOnNothingIsACopy() {
        var copies = CapsLockCopies()
        #expect(!copy(&copies, saysOn: true, lockOn: false, at: 5, now: 5.001))
        #expect(!copy(&copies, saysOn: true, lockOn: false, at: 5.2, now: 5.201))
    }

    @Test func aCopyWhileTheLockStaysOnIsLetThrough() {
        var copies = CapsLockCopies()
        #expect(!press(&copies, at: 1))
        #expect(!copy(&copies, saysOn: true, lockOn: true, at: 1.034, now: 1.035))
    }
}
