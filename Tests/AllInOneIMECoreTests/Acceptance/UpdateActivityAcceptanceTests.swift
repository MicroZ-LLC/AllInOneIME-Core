import Foundation
import Testing
@testable import AllInOneIMECore

struct UpdateActivityAcceptanceTests {
    @Test func startsAsUsedAtTheGivenUptime() {
        var activity = UpdateActivity(uptime: 1000, asleep: 500)
        #expect(activity.last == 1000)
        activity.look(uptime: 2000, asleep: 500)
        #expect(activity.last == 1000)
    }

    @Test func exactlyOneSecondOfSleepIsNoWake() {
        var activity = UpdateActivity(uptime: 1000, asleep: 500)
        activity.look(uptime: 2000, asleep: 501)
        #expect(activity.last == 1000)
    }

    @Test func justOverOneSecondOfSleepIsAWake() {
        var activity = UpdateActivity(uptime: 1000, asleep: 500)
        activity.look(uptime: 2000, asleep: 501.001)
        #expect(activity.last == 2000)
        activity.look(uptime: 3000, asleep: 501.001)
        #expect(activity.last == 2000)
    }

    @Test func sleepAddingUpSlowlyIsNeverAWake() {
        var activity = UpdateActivity(uptime: 1000, asleep: 0)
        for step in 1...10 {
            activity.look(uptime: 1000 + Double(step) * 60, asleep: Double(step) * 0.75)
        }
        #expect(activity.last == 1000)
        activity.look(uptime: 2000, asleep: 9)
        #expect(activity.last == 2000)
    }

    @Test func useMovesTheTimeForward() {
        var activity = UpdateActivity(uptime: 1000, asleep: 0)
        activity.used(at: 1500)
        #expect(activity.last == 1500)
    }

    @Test func useWithAnEarlierUptimeChangesNothing() {
        var activity = UpdateActivity(uptime: 1000, asleep: 0)
        activity.used(at: 999)
        #expect(activity.last == 1000)
        activity.used(at: 1500)
        activity.used(at: 1200)
        #expect(activity.last == 1500)
    }

    @Test func aSmallerTotalIsOnlyRemembered() {
        var activity = UpdateActivity(uptime: 1000, asleep: 100)
        activity.look(uptime: 2000, asleep: 10)
        #expect(activity.last == 1000)
        activity.look(uptime: 3000, asleep: 12)
        #expect(activity.last == 3000)
    }

    @Test func aMacJustWokenIsNotQuietForTenMinutes() {
        var activity = UpdateActivity(uptime: 1000, asleep: 0)
        let idle: TimeInterval = 1000 + 3600
        activity.look(uptime: idle, asleep: 0)
        #expect(UpdateQuiet(lastKey: activity.last).isQuiet(now: idle))
        let woken = idle + 1
        activity.look(uptime: woken, asleep: 8 * 3600)
        #expect(!UpdateQuiet(lastKey: activity.last).isQuiet(now: woken))
        activity.look(uptime: woken + 599, asleep: 8 * 3600)
        #expect(!UpdateQuiet(lastKey: activity.last).isQuiet(now: woken + 599))
        activity.look(uptime: woken + 600, asleep: 8 * 3600)
        #expect(UpdateQuiet(lastKey: activity.last).isQuiet(now: woken + 600))
    }
}
