import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: what the app is asked, and in which order", .serialized)
struct PackSwitchOrderAcceptanceTests {
    static let goodTrial = ["types 1.0.0", "swap", "reload 1.1.0", "types 1.1.0"]
    static let untilTheTrial = ["index: live 1.0.0", "quiet: live 1.0.0", "archive 1.1.0: live 1.0.0", "unpacked: live 1.0.0", "quiet: live 1.0.0",
                                "types 1.0.0: live 1.0.0", "swap: live 1.0.0, spare 1.1.0, refused 1.1.0",
                                "swapped: live 1.1.0, spare 1.0.0, refused 1.1.0", "reload 1.1.0: live 1.1.0, spare 1.0.0, refused 1.1.0",
                                "types 1.1.0: live 1.1.0, spare 1.0.0, refused 1.1.0"]

    @Test func aGoodTrialWaitsForQuietTwiceThenTypesSwapsReloadsAndTypesAgain() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        #expect(try await rig.run() == .installed(rig.installed(new)))
        #expect(rig.shell.diary == ["index", "quiet", "archive 1.1.0", "quiet"] + Self.goodTrial)
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func aBadTrialSwapsBackAndReloadsOnceMore() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        #expect(try await rig.run() == .failed)
        #expect(rig.shell.diary == ["index", "quiet", "archive 1.1.0", "quiet"] + Self.goodTrial + ["swap", "reload 1.0.0"])
        #expect(rig.holds(rig.old))
    }

    @Test func theRefusalAndAWholeSpareAreThereFromBeforeTheSwapUntilTheGoodTrialIsOver() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let film = rig.film()
        try await rig.run()
        #expect(film.withLock { $0 } == Self.untilTheTrial)
        #expect(rig.look == "live 1.1.0")
    }

    @Test func afterABadTrialTheNewPackIsDeletedOnlyWhenTheOldOneIsLoadedAgain() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        rig.shell.answers(true, false)
        let film = rig.film()
        try await rig.run()
        #expect(film.withLock { $0 } == Self.untilTheTrial + ["swap: live 1.1.0, spare 1.0.0, refused 1.1.0",
                                                             "swapped: live 1.0.0, spare 1.1.0, refused 1.1.0",
                                                             "reload 1.0.0: live 1.0.0, spare 1.1.0, refused 1.1.0"])
        #expect(rig.look == "live 1.0.0, refused 1.1.0")
    }

    struct Waits: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let at: [Int]
        let calls: [String]
    }

    static let waits = [
        Waits(testDescription: "before the download", at: [1],
              calls: ["index", "quiet", "config", "index", "quiet", "archive 1.1.0", "quiet"]),
        Waits(testDescription: "before the switch", at: [2],
              calls: ["index", "quiet", "archive 1.1.0", "quiet", "config", "index", "quiet", "quiet"]),
        Waits(testDescription: "twice before the download and once before the switch", at: [1, 2, 4],
              calls: ["index", "quiet", "config", "index", "quiet", "config", "index", "quiet", "archive 1.1.0", "quiet",
                      "config", "index", "quiet", "quiet"]),
        Waits(testDescription: "again and again before the switch", at: [2, 4, 5],
              calls: ["index", "quiet", "archive 1.1.0", "quiet", "config", "index", "quiet", "quiet", "config", "index", "quiet",
                      "config", "index", "quiet", "quiet"]),
    ]

    @Test(arguments: waits)
    func afterEveryWaitTheSettingsAndTheIndexAreReadAgain(_ waits: Waits) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        for place in waits.at { rig.shell.waits(place) }
        #expect(try await rig.run() == .installed(rig.installed(new)))
        #expect(rig.shell.diary == waits.calls + Self.goodTrial)
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func withoutATrialThePackIsPutInPlaceThenLoadedAgainAndNoSpareOrRecordIsMade() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), film = rig.film()
        #expect(try await rig.run(app: rig.shell.app(trial: false)) == .installed(rig.installed(new)))
        #expect(rig.shell.diaryWithoutSwaps == ["index", "quiet", "archive 1.1.0", "quiet", "reload 1.1.0"])
        #expect(PackSwitchRig.showsNoTrial(film), "\(film.withLock { $0 })")
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func aClickMakesTheSwitchAtOnceAndAsksForNeitherQuietNorTheSettings() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), film = rig.film()
        #expect(try await rig.click() == rig.installed(new))
        #expect(rig.shell.diary == ["index", "archive 1.1.0"] + Self.goodTrial)
        #expect(film.withLock { $0 } == Self.untilTheTrial.filter { !$0.hasPrefix("quiet") })
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func withNothingNewerOnlyTheIndexIsRead() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let before = rig.everything
        for version in ["1.0.0", "0.9.0"] {
            try rig.offer(PackSwitchRig.Offer(version: version))
            #expect(try await rig.run() == .upToDate)
            await #expect(throws: LanguagePackError.noNewerVersion(rig.pack.id)) { try await rig.click() }
        }
        #expect(rig.shell.diary == ["index", "index", "index", "index"])
        #expect(rig.changes(since: before) == [])
    }

    @Test func withUpdatesOffOrWithoutThePackNotEvenTheIndexIsRead() async throws {
        let rig = try PackSwitchRig(), empty = try PackSwitchRig(installed: nil)
        defer { rig.cleanUp(); empty.cleanUp() }
        var off = Config.fresh
        off.checkForUpdates = false
        _ = try rig.offerNew("1.1.0")
        _ = try empty.offerNew("1.1.0")
        #expect(try await rig.run(config: off) == .off)
        #expect(try await empty.run() == .notInstalled)
        #expect(rig.shell.diary == [] && empty.shell.diary == [])
        #expect(rig.look == "live 1.0.0" && empty.names == [])
    }

    @Test func withoutAnAppTheUpdateIsTodaysWithOneReadOfTheIndex() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), film = rig.film(), library = try rig.library()
        let outcome = await rig.here { await LanguagePackAutoUpdate.run(library: library, config: .fresh, now: rig.start) }
        #expect(outcome == .installed(rig.installed(new)))
        #expect(rig.shell.diaryWithoutSwaps == ["index", "archive 1.1.0"])
        #expect(PackSwitchRig.showsNoTrial(film), "\(film.withLock { $0 })")
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func aClickWithoutAnAppIsTodaysInstallWithOneReadOfTheIndex() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), film = rig.film(), library = try rig.library()
        let record = try await rig.here { try await LanguagePackAutoUpdate.install(rig.pack, library: library) }
        #expect(record == rig.installed(new))
        #expect(rig.shell.diaryWithoutSwaps == ["index", "archive 1.1.0"])
        #expect(PackSwitchRig.showsNoTrial(film), "\(film.withLock { $0 })")
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func theImmediateAppNeverWaitsMakesNoTrialAndKnowsNoLimit() async throws {
        let app = LanguagePackShell.immediate
        #expect(try await app.untilQuiet() == false)
        let (makesATrial, room) = (app.types != nil, app.freeBytes(FileManager.default.temporaryDirectory))
        #expect(!makesATrial && room == nil)
        await app.reload()
    }
}
