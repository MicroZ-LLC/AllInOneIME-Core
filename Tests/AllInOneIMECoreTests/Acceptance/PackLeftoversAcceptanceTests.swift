import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("What an interrupted update leaves in the folder of the packs", .serialized)
struct PackLeftoversAcceptanceTests {
    static let day: TimeInterval = 86_400, minute: TimeInterval = 60

    private func put(_ names: [String], age: TimeInterval, in rig: PackSwitchRig) throws {
        for name in names {
            try PackSwitchRig.write(["\(name)/data/default.yaml": "left over"], to: rig.store.directory)
            let folder = rig.store.directory.appendingPathComponent(name)
            try FileManager.default.setAttributes([.modificationDate: Date() - age], ofItemAtPath: folder.path)
        }
    }

    static func leftovers(_ mark: String) -> [String] {
        LanguagePack.catalog.flatMap { [".\($0.id).removing-\(mark)", ".\($0.id).tmp-\(mark)"] }
    }

    @Test func onlyLeftoversOlderThanADayAreDeletedForEveryPack() throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let fresh = Self.leftovers("fresh"), old = Self.leftovers("old")
        try put(fresh, age: Self.day - Self.minute, in: rig)
        try put(old, age: Self.day + Self.minute, in: rig)
        #expect(old.count >= 6 && Set(old).isSubset(of: rig.allNames), "the control: \(rig.allNames)")
        rig.store.clearLeftovers()
        #expect(rig.allNames == (fresh + ["zh-pinyin"]).sorted())
        #expect(rig.look == "live 1.0.0" && rig.holds(rig.old))
    }

    @Test func theAgeCanBeGiven() throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try put([".zh-pinyin.tmp-an-hour"], age: 60 * Self.minute, in: rig)
        try put([".zh-pinyin.tmp-two-hours"], age: 120 * Self.minute, in: rig)
        rig.store.clearLeftovers(olderThan: 90 * Self.minute)
        #expect(rig.allNames == [".zh-pinyin.tmp-an-hour", "zh-pinyin"])
        rig.store.clearLeftovers(olderThan: 0)
        #expect(rig.allNames == ["zh-pinyin"])
    }

    @Test func whatIsNoLeftoverStaysHoweverOldItIs() throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try rig.keep(target: "1.1.0", refused: true)
        let others = [".zh-pinyin.spare", ".other.tmp-1", ".zh-pinyin.tmpfile", ".zh-pinyin.kept-1", "zh-pinyin.tmp-1", "ko-hangul"]
        try put(others, age: 0, in: rig)
        for name in rig.allNames {
            let item = rig.store.directory.appendingPathComponent(name).path
            try FileManager.default.setAttributes([.modificationDate: Date() - 365 * Self.day], ofItemAtPath: item)
        }
        let before = rig.everything
        rig.store.clearLeftovers()
        #expect(rig.changes(since: before) == [])
        #expect(rig.allNames == (others + [rig.recordName, "zh-pinyin"]).sorted())
    }

    @Test func withoutAFolderThereIsNothingToClearOrSettleAndNoneIsMade() throws {
        let rig = try PackSwitchRig(installed: nil)
        defer { rig.cleanUp() }
        rig.store.clearLeftovers()
        #expect(!rig.store.settle(rig.pack))
        #expect(!FileManager.default.fileExists(atPath: rig.store.directory.path))
    }

    @Test func aStartDuringADownloadDoesNotTakeItsFolderAway() async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.offerNew("1.1.0"), store = rig.store
        for call in [PackSwitchCall.archive, .unpacked] {
            rig.shell.on(call) {
                store.clearLeftovers()
                #expect(!store.settle(.chinesePinyin))
            }
        }
        #expect(try await rig.run() == .installed(rig.installed(new)))
        #expect(rig.look == "live 1.1.0" && rig.holds(new.files))
    }

    struct Start: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let live: String, spare: String
        var target: String?
        var refused: Bool?
        var refusedBefore: [String]?
        var hasRecord = true
        let movesBack: Bool
    }

    static let starts = [
        Start(testDescription: "the refused version is live", live: "1.1.0", spare: "1.0.0", target: "1.1.0", refused: true, movesBack: true),
        Start(testDescription: "no record", live: "1.1.0", spare: "1.0.0", hasRecord: false, movesBack: false),
        Start(testDescription: "a record of a failed download", live: "1.1.0", spare: "1.0.0", target: "1.1.0", movesBack: false),
        Start(testDescription: "a record that says no refusal", live: "1.1.0", spare: "1.0.0", target: "1.1.0", refused: false, movesBack: false),
        Start(testDescription: "a refusal of the spare itself", live: "1.0.0", spare: "1.1.0", target: "1.1.0", refused: true, movesBack: false),
        Start(testDescription: "a refusal of a higher version", live: "1.1.0", spare: "1.0.0", target: "1.2.0", refused: true, movesBack: false),
        Start(testDescription: "a refusal of no version", live: "1.1.0", spare: "1.0.0", refused: true, movesBack: false),
        Start(testDescription: "the live version was refused before a higher one", live: "1.1.0", spare: "1.0.0", target: "1.2.0", refused: true,
              refusedBefore: ["1.1.0"], movesBack: true),
        Start(testDescription: "the live version was refused before a failed download", live: "1.1.0", spare: "1.0.0", target: "1.2.0",
              refusedBefore: ["1.0.5", "1.1.0"], movesBack: true),
        Start(testDescription: "only other versions were refused before", live: "1.1.0", spare: "1.0.0", target: "1.3.0", refused: true,
              refusedBefore: ["1.0.5", "1.2.0"], movesBack: false),
    ]

    @Test(arguments: starts)
    func onlyALiveVersionThatWasRefusedGivesWayToTheSpare(_ start: Start) throws {
        let rig = try PackSwitchRig(installed: start.spare)
        defer { rig.cleanUp() }
        try FileManager.default.moveItem(at: rig.store.folder(rig.pack), to: PackSwitchRig.spare(rig.pack, in: rig.store))
        let live = try PackSwitchRig.files(rig.pack, start.live)
        try rig.putInstalled(live, version: start.live)
        if start.hasRecord { try rig.keep(target: start.target, refused: start.refused, refusedBefore: start.refusedBefore) }
        let record = rig.record

        #expect(rig.store.settle(rig.pack) == start.movesBack)
        #expect(rig.holds(start.movesBack ? rig.old : live) && !rig.hasSpare)
        #expect(rig.record == record, "the record stays as it was")
        #expect(rig.names == (start.hasRecord ? [rig.recordName] : []) + ["zh-pinyin"], "\(rig.names)")
        #expect(!rig.store.settle(rig.pack) && rig.version == (start.movesBack ? start.spare : start.live))
    }

    @Test(arguments: starts)
    func onlyThePackThatIsPutBackAtTheStartIsDeployedAgain(_ start: Start) throws {
        let rig = try PackSwitchRig(installed: start.spare)
        defer { rig.cleanUp() }
        let live = rig.store.folder(rig.pack), spare = PackSwitchRig.spare(rig.pack, in: rig.store)
        try FileManager.default.moveItem(at: live, to: spare)
        try rig.putInstalled(try PackSwitchRig.files(rig.pack, start.live), version: start.live)
        if start.hasRecord { try rig.keep(target: start.target, refused: start.refused, refusedBefore: start.refusedBefore) }
        for folder in [live, spare] { try PackSwitchRig.setChanged(folder, to: rig.start - 30 * Self.day) }

        let lastDeployment = Date()
        rig.store.settle(rig.pack)
        #expect(try PackSwitchRig.isDeployedAgain(live, after: lastDeployment) == start.movesBack)
        let settled = try PackSwitchRig.changed(live)
        rig.store.settle(rig.pack)
        #expect(try PackSwitchRig.changed(live) == settled, "a start with nothing to put back asks for no deployment")
    }

    @Test func aSpareIsNoPackWhenThePackWasRemoved() throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try FileManager.default.moveItem(at: rig.store.folder(rig.pack), to: PackSwitchRig.spare(rig.pack, in: rig.store))
        try rig.keep(target: "1.1.0", refused: true)
        #expect(!rig.store.settle(rig.pack))
        #expect(rig.version == nil && !rig.hasSpare)
    }
}
