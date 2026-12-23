import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("A pack is switched when the app says so: what can change during a wait", .serialized)
struct PackSwitchWaitingAcceptanceTests {
    static let beforeTheDownload = 1, beforeTheSwitch = 2
    static let places = [beforeTheDownload, beforeTheSwitch]

    private func waiting(_ place: Int, _ meanwhile: @escaping @Sendable (PackSwitchRig, PackSwitchRig.Offer) throws -> Void,
                         check: (PackSwitchRig, LanguagePackAutoUpdate.Outcome, _ before: [String: String]) async throws -> Void) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), before = rig.everything
        rig.shell.waits(place) { try meanwhile(rig, new) }
        let outcome = try await rig.run()
        #expect(rig.shell.count(.types) == 0 && rig.shell.count(.swap) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.shell.count(.archive) == place - 1, "nothing is downloaded after the wait: \(rig.shell.diary)")
        try await check(rig, outcome, before)
    }

    @Test(arguments: places, [true, false])
    func aVersionWithdrawnMeanwhileIsNotInstalled(place: Int, theOldOneIsStillOffered: Bool) async throws {
        try await waiting(place) { rig, _ in
            if theOldOneIsStillOffered { try rig.offer(PackSwitchRig.Offer(version: "1.0.0")) } else { try rig.offer() }
        } check: { rig, outcome, before in
            #expect(outcome == .upToDate && rig.shell.count(.index) == 2)
            #expect(rig.changes(since: before) == [])
        }
    }

    @Test(arguments: places)
    func aVersionThatMeanwhileWantsANewerAppIsNotInstalled(place: Int) async throws {
        try await waiting(place) { rig, new in
            var later = new
            later.minAppVersion = "0.8.0"
            try rig.offer(later)
        } check: { rig, outcome, before in
            #expect(outcome == .upToDate && rig.shell.count(.index) == 2)
            #expect(rig.changes(since: before) == [])
        }
    }

    @Test(arguments: places, [true, false])
    func updatesSwitchedOffMeanwhileStopIt(place: Int, theAppStillHasSettings: Bool) async throws {
        try await waiting(place) { rig, _ in
            var off = Config.fresh
            off.checkForUpdates = false
            rig.shell.settings(theAppStillHasSettings ? off : nil)
        } check: { rig, outcome, before in
            #expect(outcome == .off && rig.shell.count(.config) == 1 && rig.shell.count(.index) == 1, "\(rig.shell.diary)")
            #expect(rig.changes(since: before) == [])
        }
    }

    @Test(arguments: places)
    func aPackRemovedMeanwhileStaysRemoved(place: Int) async throws {
        try await waiting(place) { rig, _ in
            try rig.store.remove(rig.pack)
        } check: { rig, outcome, _ in
            #expect(outcome == .notInstalled && rig.shell.count(.index) == 1, "\(rig.shell.diary)")
            #expect(rig.names == [] && !rig.store.settle(rig.pack) && rig.version == nil, "\(rig.names)")
        }
    }

    @Test(arguments: places, ["1.1.0", "1.2.0"])
    func aPackThatIsAlreadyThatNewMeanwhileIsLeftAlone(place: Int, version: String) async throws {
        try await waiting(place) { rig, _ in
            try rig.putInstalled(PackSwitchRig.files(rig.pack, version), version: version)
        } check: { rig, outcome, _ in
            let files = try PackSwitchRig.files(rig.pack, version)
            #expect(outcome == .upToDate && rig.holds(files) && rig.names == ["zh-pinyin"], "\(rig.names)")
        }
    }

    @Test(arguments: places)
    func roomThatIsGoneMeanwhileStopsItWithoutCountingIt(place: Int) async throws {
        try await waiting(place) { rig, _ in
            rig.shell.free { 0 }
        } check: { rig, _, before in
            #expect(rig.changes(since: before) == [])
            rig.shell.free { nil }
            let isIn = try await rig.update(by: .silentUpdate)
            #expect(isIn, "with room again it isn't held back")
        }
    }

    @Test(arguments: places)
    func anAppThatEndsTheWaitWithAnErrorStopsItWithoutCountingIt(place: Int) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let before = rig.everything
        rig.shell.on(.quiet, place) { throw CancellationError() }
        #expect(try await rig.update(by: .silentUpdate) == false)
        #expect(rig.shell.count(.types) == 0 && rig.shell.count(.archive) == place - 1, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [])
    }

    @Test(arguments: places, [nil, 2])
    func anIndexThatCannotBeReadAfterTheWaitStopsItAndCountsNothing(place: Int, earlierFailures: Int?) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        if let earlierFailures { try rig.keep(target: "1.1.0", failures: earlierFailures) }
        let before = rig.everything
        rig.shell.waits(place) { rig.breakIndex() }
        #expect(try await rig.run() == .failed)
        #expect(rig.shell.count(.index) == 2 && rig.shell.count(.types) == 0 && rig.shell.count(.reload) == 0, "\(rig.shell.diary)")
        #expect(rig.changes(since: before) == [])

        try rig.offer(new)
        rig.shell.startAgain()
        #expect(try await rig.run(hours: 0.1) == .installed(rig.installed(new)), "it isn't held back for six hours")
    }

    @Test(arguments: places)
    func aHigherVersionOfferedMeanwhileIsTheOneThatIsSwitchedTo(place: Int) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let first = try rig.offerNew("1.1.0"), higher = try rig.publish("1.2.0")
        let unpacked = Locked<[String]>(initialState: [])
        rig.shell.waits(place) { try rig.offer(first, higher) }
        rig.shell.on(.archive, place) { unpacked.withLock { $0 = rig.names.filter { $0.contains(".tmp-") } } }
        #expect(try await rig.run() == .installed(rig.installed(higher)))
        #expect(rig.shell.diary.filter { $0.hasPrefix("archive") } == (place == 1 ? [] : ["archive 1.1.0"]) + ["archive 1.2.0"])
        #expect(rig.shell.diary.suffix(4) == ["types 1.0.0", "swap", "reload 1.2.0", "types 1.2.0"])
        #expect(unpacked.withLock { $0 }.count == 1, "the folder of 1.1.0 is gone before 1.2.0 is downloaded: \(unpacked.withLock { $0 })")
        #expect(rig.holds(higher.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test(arguments: places)
    func theSameVersionWithOtherBytesIsDownloadedAgain(place: Int) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        _ = try rig.offerNew("1.1.0")
        let replaced = try rig.publish("1.1.0", adding: ["replaced.txt": "the second 1.1.0"])
        rig.shell.waits(place) { try rig.offer(replaced) }
        #expect(try await rig.run() == .installed(rig.installed(replaced)))
        #expect(rig.shell.count(.archive) == place && rig.shell.count(.types) == 2, "\(rig.shell.diary)")
        #expect(rig.holds(replaced.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func theSameVersionAndBytesAtAnotherAddressAreNotDownloadedAgain() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0")
        rig.shell.waits(Self.beforeTheSwitch) {
            var moved = new
            moved.url = "assets/moved/nothing-is-here.tar.xz"
            try rig.offer(PackSwitchRig.Offer(version: "1.0.0"), moved)
        }
        #expect(try await rig.run() == .installed(rig.installed(new)))
        #expect(rig.shell.count(.archive) == 1 && rig.shell.count(.index) == 2, "\(rig.shell.diary)")
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }

    @Test func theUnpackedFolderIsNotUsedForAVersionThatCameBackAfterAnotherOne() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), higher = try rig.publish("1.2.0")
        rig.shell.waits(2) { try rig.offer(new, higher) }
        rig.shell.waits(4) { try rig.offer(new) }
        #expect(try await rig.run() == .installed(rig.installed(new)))
        #expect(rig.shell.diary.filter { $0.hasPrefix("archive") } == ["archive 1.1.0", "archive 1.2.0", "archive 1.1.0"])
        #expect(rig.holds(new.files) && rig.names == ["zh-pinyin"], "\(rig.names)")
    }
}
