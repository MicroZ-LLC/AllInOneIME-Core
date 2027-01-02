@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct KeptResultWireAcceptanceTests {
    enum Leaving: CaseIterable { case escape, anotherField }

    private static let row = "Last @improve · 3 versions"

    private func leave(_ thread: KeptWireThread, _ way: Leaving) throws {
        switch way {
        case .escape: try thread.escape()
        case .anotherField:
            try thread.leave()
            try thread.enter(1)
        }
    }

    @Test(arguments: Leaving.allCases)
    func theLastResultIsOfferedAgainInItsField(_ way: Leaving) throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        try leave(thread, way)
        let offered = try thread.offered()
        #expect(offered == Self.row)
    }

    @Test func openingItShowsTheVersionsAndAsksNobody() throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        try thread.escape()
        let rows = try thread.rows(), row = try #require(rows.firstIndex(of: Self.row), "\(rows)")
        try pc.click(row: row)
        #expect(try thread.composer().isLevelTwo)
        let shown = try thread.shown()
        #expect(pc.host.versions.allSatisfy(shown.contains), "\(shown)")
        #expect(pc.host.requests == 1)
    }

    @Test func itIsKeptForTenMinutesOnly() throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        try thread.escape()
        let waited = pc.host.timers.fire()
        #expect(!waited.isEmpty && waited.allSatisfy { $0 == 600 }, "\(waited)")
        let offered = try thread.offered()
        #expect(offered == nil)
        #expect(pc.host.keptResults?.isEmpty == true, "nothing stays in memory")
    }

    @Test(arguments: Leaving.allCases)
    func theTenMinutesStartOnceTheResultIsLeft(_ way: Leaving) throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        #expect(pc.host.timers.fire() == [600], "ten minutes with the result on screen")
        try leave(thread, way)
        #expect(pc.host.timers.fire().allSatisfy { $0 == 600 })
        let offered = try thread.offered()
        #expect(offered == nil, "ten minutes after it was left")
    }

    @Test(arguments: Leaving.allCases)
    func aTimerSetBeforeTheResultWasLeftDoesNotCutItShort(_ way: Leaving) throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        let early = pc.host.timers.take()
        try leave(thread, way)
        early.forEach { $0() }
        let offered = try thread.offered()
        #expect(offered == Self.row, "it was only just left")
    }

    @Test func anotherFieldOfTheAppIsNotOfferedIt() throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        try thread.escape()
        try thread.leave()
        try thread.enter(2)
        let offered = try thread.offered()
        #expect(offered == nil)
        try thread.escape()
        try thread.leave()
        try thread.enter(1)
        let again = try thread.offered()
        #expect(again == Self.row, "its own field still is")
    }

    @Test(arguments: [UInt32(7), 8])
    func aFieldOfAnotherThreadOrProcessIsNotOfferedIt(pid: UInt32) throws {
        let pc = KeptWirePC(), thread = try pc.thread(pid: 7)
        try thread.enter(1)
        try thread.improve()
        try thread.escape()
        let other = try pc.thread(pid: pid)
        try other.enter(1)
        let offered = try other.offered()
        #expect(offered == nil, "each thread of a process counts its fields from 1")
    }

    @Test(arguments: [
        "weixin.exe", "slack.exe", "ms-teams.exe", "chrome.exe", "msedge.exe", "firefox.exe", "windowsterminal.exe", "1password.exe",
    ])
    func notWhereChatsCantBeToldApartNorWhereNothingIsKept(_ process: String) throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1, KeptWireThread.field(process))
        try thread.improve()
        try thread.escape()
        let offered = try thread.offered()
        #expect(offered == nil)
    }

    @Test func typingAPasswordForgetsIt() throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1)
        try thread.improve()
        try thread.escape()
        try thread.leave()
        try thread.enter(2, KeptWireThread.field(secure: true, scopes: [31]))
        try thread.type("a")
        try thread.leave()
        try thread.enter(1)
        let offered = try thread.offered()
        #expect(offered == nil)
    }

    @Test func aPrivateFieldsResultIsNotKept() throws {
        let pc = KeptWirePC(), thread = try pc.thread()
        try thread.enter(1, KeptWireThread.field(scopes: [WireField.privateScope]))
        try thread.improve()
        #expect(pc.host.keptResults?.isEmpty == true)
        try thread.escape()
        let offered = try thread.offered()
        #expect(offered == nil)
    }
}
