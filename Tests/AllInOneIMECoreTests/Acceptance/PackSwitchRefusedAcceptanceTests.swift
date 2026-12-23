import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: a refused version stays refused", .serialized)
struct PackSwitchRefusedAcceptanceTests {
    private func isNotTriedAgain(_ rig: PackSwitchRig, hours: Double) async throws {
        rig.shell.startAgain()
        #expect(try await rig.run(hours: hours) == .upToDate)
        #expect(rig.shell.count(.archive) == 0 && rig.shell.count(.types) == 0 && rig.shell.count(.quiet) == 0, "\(rig.shell.diary)")
        #expect(rig.version == "1.0.0" && rig.holds(rig.old))
    }

    @Test func indexesThatCannotBeReadKeepTheRefusal() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0")
        rig.breakIndex()
        for hours in [7.0, 14, 21] {
            #expect(try await rig.run(hours: hours) == .failed)
            #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.store.autoUpdateKeepsFailing(rig.pack))
        }
        try rig.offer(bad)
        try await isNotTriedAgain(rig, hours: 28)
        #expect(rig.look == "live 1.0.0, refused 1.1.0")
    }

    @Test func anIndexThatCannotBeReadHoldsTheNextTryBackForSixHoursAlsoWithARefusal() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0"), higher = try rig.publish("1.2.0")
        rig.breakIndex()
        #expect(try await rig.run(hours: 7) == .failed)
        try rig.offer(bad, higher)
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 12.9) == .waiting)
        #expect(rig.shell.diary == [])
        #expect(try await rig.run(hours: 13.1) == .installed(rig.installed(higher)))
        #expect(rig.look == "live 1.2.0")
    }

    @Test func aLowerVersionIsNotTakenInsteadOfTheRefusedOne() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.2.0")
        try rig.offer(rig.publish("1.1.0"), bad)
        try await isNotTriedAgain(rig, hours: 7)
        #expect(rig.look == "live 1.0.0, refused 1.2.0")
    }

    enum Higher: String, Sendable, CaseIterable, CustomTestStringConvertible {
        case hadNoRoom, couldNotBeDownloaded, didNotTypeEither
        var testDescription: String { "the higher one \(rawValue)" }
        var calls: [PackSwitchCall: Int] {
            switch self {
            case .hadNoRoom: return [.archive: 0, .types: 0]
            case .couldNotBeDownloaded: return [.archive: 1, .types: 0]
            case .didNotTypeEither: return [.archive: 1, .types: 2]
            }
        }
    }

    @Test(arguments: Higher.allCases)
    func theRefusedVersionOfferedAgainAfterAHigherOneWasWithdrawnIsNotTriedAgain(_ higher: Higher) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0")
        var next = try rig.publish("1.2.0")
        if higher == .couldNotBeDownloaded { next.sha256 = String(repeating: "0", count: 64) }
        try rig.offer(bad, next)
        if higher == .hadNoRoom { rig.shell.free { 0 } }
        rig.shell.answers(true, false)
        try await rig.run(hours: 7)
        #expect(higher.calls.allSatisfy { rig.shell.count($0) == $1 } && rig.version == "1.0.0", "the control: \(rig.shell.diary)")

        rig.shell.free { nil }
        try rig.offer(bad)
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 14) == .upToDate, "1.1.0 didn't type on this Mac: it isn't tried again by itself")
        #expect(rig.shell.count(.archive) == 0 && rig.shell.count(.types) == 0, "\(rig.shell.diary)")
        #expect(rig.version == "1.0.0")
    }

    private func rigThatRefusedTwo(by caller: PackSwitchRig.Caller = .silentUpdate) async throws -> (PackSwitchRig, [PackSwitchRig.Offer]) {
        let rig = try PackSwitchRig(), refused = try await [rig.refuse("1.1.0"), rig.publish("1.2.0")]
        try rig.offer(refused)
        rig.shell.answers(true, false)
        #expect(try await rig.update(by: caller, hours: 7) == false)
        #expect(rig.look == "live 1.0.0, refused 1.2.0", "the control")
        rig.shell.startAgain()
        return (rig, refused)
    }

    @Test(arguments: PackSwitchRig.Caller.allCases)
    func everyVersionThatDidNotTypeStaysRefusedWhateverIsOfferedLater(theSecondIsRefusedBy caller: PackSwitchRig.Caller) async throws {
        let (rig, refused) = try await rigThatRefusedTwo(by: caller), third = try rig.publish("1.3.0")
        defer { rig.cleanUp() }
        try rig.offer(refused + [third])
        rig.breakArchive(of: third)
        #expect(try await rig.run(hours: 14) == .failed)
        rig.breakIndex()
        #expect(try await rig.run(hours: 21) == .failed)
        rig.shell.startAgain()
        var sameAsTheFirst = refused[0]
        sameAsTheFirst.version = "1.1"
        for (hours, offers) in [(28.0, refused), (35, [refused[0]]), (42, [sameAsTheFirst]), (49, refused)] {
            try rig.offer(offers)
            #expect(try await rig.run(hours: hours) == .upToDate, "\(offers.map(\.version)) after \(hours) hours")
        }
        #expect(rig.shell.count(.archive) == 0 && rig.shell.count(.types) == 0 && rig.holds(rig.old), "\(rig.look), \(rig.shell.diary)")
        #expect(try await rig.click() == rig.installed(refused[1]), "a click tries it again")
        #expect(rig.look == "live 1.2.0")
    }

    @Test func whatWasRefusedIsForgottenWhenNothingNewerIsOffered() async throws {
        let (rig, refused) = try await rigThatRefusedTwo()
        defer { rig.cleanUp() }
        try rig.offer(PackSwitchRig.Offer(version: "1.0.0"))
        #expect(try await rig.run(hours: 14) == .upToDate)
        #expect(rig.look == "live 1.0.0" && rig.names == ["zh-pinyin"], "\(rig.names)")
        try rig.offer(refused[0])
        #expect(try await rig.run(hours: 21) == .installed(rig.installed(refused[0])), "it is a new version again")
    }

    @Test func whatWasRefusedIsForgottenWhenANewerVersionTypes() async throws {
        let (rig, refused) = try await rigThatRefusedTwo(), third = try rig.publish("1.3.0")
        defer { rig.cleanUp() }
        try rig.offer(refused + [third])
        #expect(try await rig.run(hours: 14) == .installed(rig.installed(third)))
        #expect(rig.look == "live 1.3.0" && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func whatAClickRefusedIsNotTriedByTheSilentUpdate() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        await #expect(throws: LanguagePackError.doesNotType(rig.pack.id)) { try await rig.click() }
        #expect(rig.look == "live 1.0.0, refused 1.1.0" && rig.store.autoUpdateKeepsFailing(rig.pack))
        try await isNotTriedAgain(rig, hours: 7)
    }

    @Test func aClickThatCannotDownloadLeavesTheRefusal() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0"), before = rig.everything
        var broken = bad
        broken.sha256 = String(repeating: "0", count: 64)
        try rig.offer(broken)
        await #expect(throws: LanguagePackError.hashMismatch) { try await rig.click() }
        #expect(rig.changes(since: before) == [])
        try rig.offer(bad)
        try await isNotTriedAgain(rig, hours: 7)
    }

    @Test(arguments: [#"{"target":"1.1.0","failures":2,"failed":SINCE}"#, #"{"failures":3,"failed":SINCE}"#,
                      #"{"target":"1.1.0","failures":2,"failed":SINCE,"refused":null}"#])
    func aRecordOfAnOlderAppIsReadAndHoldsNothingBackAfterSixHours(json: String) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), file = rig.store.directory.appendingPathComponent(rig.recordName)
        func write(hoursAgo: Double) throws {
            let since = (rig.start - hoursAgo * PackSwitchRig.hour).timeIntervalSinceReferenceDate
            try Data(json.replacingOccurrences(of: "SINCE", with: "\(since)").utf8).write(to: file)
        }
        try write(hoursAgo: 5.9)
        #expect(try await rig.run() == .waiting)
        try write(hoursAgo: 6.1)
        #expect(try await rig.run() == .installed(rig.installed(new)))
        #expect(rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func theFailuresOfAnOlderAppGoOnBeingCounted() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        var broken = try rig.publish("1.1.0")
        broken.sha256 = String(repeating: "0", count: 64)
        try rig.offer(broken)
        try rig.keep(target: "1.1.0", failures: 2)
        #expect(!rig.store.autoUpdateKeepsFailing(rig.pack))
        #expect(try await rig.run() == .failed)
        let record = try #require(rig.record)
        #expect(record.target == "1.1.0" && record.failures == 3 && record.refused != true)
        #expect(rig.store.autoUpdateKeepsFailing(rig.pack))
    }

    @Test func aPackRemovedAndDownloadedAnewStartsWithoutTheRefusal() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let bad = try await rig.refuse("1.1.0"), next = try rig.publish("1.2.0")
        try rig.store.remove(rig.pack)
        #expect(rig.record == nil)
        #expect(try await rig.click() == rig.installed(bad))
        #expect(rig.look == "live 1.1.0" && rig.shell.count(.types) == 0)
        try rig.offer(bad, next)
        #expect(try await rig.run(hours: 7) == .installed(rig.installed(next)))
    }
}
