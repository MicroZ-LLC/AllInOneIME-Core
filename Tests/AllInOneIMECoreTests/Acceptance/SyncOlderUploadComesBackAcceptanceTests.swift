import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private enum Comeback: String, CaseIterable, Sendable {
    case plain, afterALocalEdit, secondOfFour, overThisVersionsUploads, theOtherMacsOverThisVersionsUploads
}

private struct ComebackRig {
    let list: SyncedListKey
    let what: String
    let p: SyncedPair
    let item: EditableItem?
    var a: ProbeMac { p.a }

    init(_ list: SyncedListKey, _ what: String) throws {
        self.list = list
        self.what = "\(list.key), \(what)"
        item = EditableItem.all.first { $0.list.key == list.key }
        p = SyncedPair(list, "comeback")
        try #require(p.ready, "setup \(self.what): \(p.report)")
        try p.asThePreviousVersionLeftThem()
    }

    var file: Data { get throws { try Data(contentsOf: p.settingsURL) } }

    func set(_ config: inout Config, _ version: String) { item?.set(&config, item!.name, version) }
    func first(_ config: inout Config) { set(&config, item?.saved ?? "") }
    func last(_ config: inout Config) { set(&config, item?.theirs ?? "") }

    @discardableResult
    func upload(by other: ProbeMac? = nil, at minute: Double, on078: Bool = true, _ change: (inout Config) -> Void) throws -> Data {
        let mac = other ?? a
        mac.edit(at: pt(minute), change)
        let report = mac.sync(at: pt(minute + 0.2))
        try #require(report.uploaded.contains(list.key), "setup \(what): \(mac.name)'s change at \(minute) is up (\(report))")
        if on078 { try p.asThePreviousVersionLeftThem() }
        return try file
    }

    func expectLatest(on config: Config, adding more: [String] = [], checkingRemoval: Bool = true, _ when: String) {
        let items = list.items(config)
        expectProbe(([list.x, list.start[2]] + more).allSatisfy(items.contains), "\(what), \(when): \([list.x] + more) kept (\(items))")
        if checkingRemoval { expectProbe(!items.contains(list.gone), "\(what), \(when): \(list.gone) stays away (\(items))") }
        if let item {
            let version = item.read(config, item.name)
            expectProbe(version == item.theirs, "\(what), \(when): the last version stays (\(version ?? "-"))")
        }
    }

    func expectICloudHoldsAsList(_ when: String) {
        let mine = ICloudSync.values(of: a.config, in: a.config.iCloudSync.categories)[list.key]
        let theirs = SyncDriveText.entry(list.key, in: p.drive)?["value"]
        expectProbe(theirs == mine, "\(what), \(when): iCloud holds A's list")
    }
}

@Suite
struct SyncOlderUploadComesBackAcceptanceTests {
    private static let based = SyncedListKey.all.filter { OlderMac.keysWithABase.contains($0.key) }

    @Test(arguments: SyncCases.some(SyncedListKey.all, Comeback.allCases, 10))
    private func anUploadThatItsMacReplacedChangesNothingWhenItComesBack(_ list: SyncedListKey, _ how: Comeback) throws {
        let rig = try ComebackRig(list, how.rawValue)
        let stale: Data
        switch how {
        case .plain, .afterALocalEdit:
            stale = try rig.upload(at: 10) { rig.first(&$0); list.add(&$0, list.y) }
            try rig.upload(at: 70) { rig.last(&$0); list.remove(&$0, list.gone); list.remove(&$0, list.y); list.add(&$0, list.x) }
        case .secondOfFour:
            try rig.upload(at: 10) { list.add(&$0, list.y) }
            stale = try rig.upload(at: 30) { rig.first(&$0); list.remove(&$0, list.y) }
            try rig.upload(at: 50) { list.remove(&$0, list.gone); list.add(&$0, list.y) }
            try rig.upload(at: 70) { rig.last(&$0); list.remove(&$0, list.y); list.add(&$0, list.x) }
        case .overThisVersionsUploads, .theOtherMacsOverThisVersionsUploads:
            if how == .overThisVersionsUploads {
                stale = try rig.upload(at: 10) { rig.first(&$0); list.add(&$0, list.y) }
            } else {
                let old = OlderMac(list, drive: rig.p.drive)
                try old.sync(at: pt(9))
                old.edit(at: pt(10)) { rig.first(&$0); list.add(&$0, list.y) }
                try #require(try old.sync(at: pt(10.2)).contains(list.key), "setup \(rig.what): 0.7.8's change is up")
                stale = try rig.file
                rig.a.sync(at: pt(11))
                try #require(rig.p.has(list.y, on: rig.a), "setup \(rig.what): \(rig.p.report)")
            }
            try rig.upload(at: 30, on078: false) { list.remove(&$0, list.gone); list.add(&$0, list.x) }
            try rig.upload(at: 50, on078: false) { rig.last(&$0); list.remove(&$0, list.start[2]) }
            try rig.upload(at: 70, on078: false) { list.remove(&$0, list.y); list.add(&$0, list.start[2]) }
        }
        rig.p.b.sync(at: pt(75))
        try stale.write(to: rig.p.settingsURL)
        let own = how == .afterALocalEdit ? [list.y] : []
        if how == .afterALocalEdit { rig.a.edit(at: pt(80)) { list.add(&$0, list.y) } }
        let before = list.items(rig.a.config)
        for run in 1...2 {
            rig.a.sync(at: pt(90 + Double(run)))
            rig.expectLatest(on: rig.a.config, adding: own, "run \(run)")
            let items = list.items(rig.a.config)
            expectProbe(items == before, "\(rig.what), run \(run): A's list is as before (\(before), \(items))")
            rig.expectICloudHoldsAsList("run \(run)")
        }
        SyncDriveText.rounds([rig.p.b, rig.a], from: 95, count: 2)
        rig.expectLatest(on: rig.p.b.config, adding: own, "on B")
        SyncDriveText.expectQuietAndEqual(list, [rig.a, rig.p.b], at: 110, rig.what)
    }

    @Test(arguments: based)
    private func anotherMacsEntryFromBetweenTwoUploadsAddsItsItemAndRevertsNothing(_ list: SyncedListKey) throws {
        let rig = try ComebackRig(list, "0.7.8 on B wrote between A's uploads")
        let first = try rig.upload(at: 10) { rig.first(&$0); list.add(&$0, list.own) }
        let view = rig.p.world.root.appendingPathComponent("view")
        probeCopyDrive(rig.p.drive, view)
        let old = OlderMac(list, drive: view)
        try old.sync(at: pt(11))
        old.edit(at: pt(40)) { list.add(&$0, list.y) }
        try #require(try old.sync(at: pt(40.2)).contains(list.key), "setup \(rig.what): B's entry is written")
        try rig.upload(at: 70) { rig.last(&$0); list.remove(&$0, list.gone); list.add(&$0, list.x) }
        let between = try Data(contentsOf: SyncDriveText.settingsURL(view))
        try #require(between != first, "setup \(rig.what)")
        try between.write(to: rig.p.settingsURL)
        for run in 1...2 {
            rig.a.sync(at: pt(90 + Double(run)))
            rig.expectLatest(on: rig.a.config, adding: [list.y], checkingRemoval: false, "run \(run)")
        }
        old.use(drive: rig.p.drive)
        for round in 0..<2 {
            try old.sync(at: pt(95 + Double(round) * 3))
            SyncDriveText.rounds([rig.p.b, rig.a], from: 96 + Double(round) * 3, count: 1)
        }
        for config in [old.config, rig.p.b.config] { rig.expectLatest(on: config, adding: [list.y], checkingRemoval: false, "on the other Macs") }
        SyncDriveText.expectQuietAndEqual(list, [rig.a, rig.p.b], at: 110, rig.what)
    }

    @Test(arguments: SyncCases.some(based, 3))
    private func whatA078MacChangesOnTopOfTheRecordIsTakenEvenIfItsClockRunsBehind(_ list: SyncedListKey) throws {
        let rig = try ComebackRig(list, "0.7.8 on top of A's record")
        try rig.upload(at: 60, on078: false) { rig.first(&$0); list.add(&$0, list.own) }
        try rig.upload(at: 70, on078: false) { list.add(&$0, list.y) }
        let old = OlderMac(list, drive: rig.p.drive)
        try old.sync(at: pt(71))
        rig.p.b.sync(at: pt(71.5))
        old.edit(at: pt(20)) { rig.last(&$0); list.remove(&$0, list.gone); list.add(&$0, list.x) }
        try #require(try old.sync(at: pt(72)).contains(list.key), "setup \(rig.what): 0.7.8's change is up")
        try #require(SyncDriveText.entry(list.key, in: rig.p.drive)?["base"] == stamp(of: rig.a, list), "setup \(rig.what): based on A's record")
        SyncDriveText.rounds([rig.a, rig.p.b], from: 73, count: 1)
        rig.expectLatest(on: rig.a.config, adding: [list.y], "a clock that runs behind")
        try old.sync(at: pt(75))
        old.edit(at: pt(80)) { list.remove(&$0, list.y); list.add(&$0, list.gone) }
        try #require(try old.sync(at: pt(80.2)).contains(list.key), "setup \(rig.what): 0.7.8's second change is up")
        SyncDriveText.rounds([rig.a, rig.p.b], from: 81, count: 1)
        try old.sync(at: pt(83))
        old.edit(at: pt(84)) { list.remove(&$0, list.gone) }
        try #require(try old.sync(at: pt(84.2)).contains(list.key), "setup \(rig.what): 0.7.8's third change is up")
        rig.a.sync(at: pt(85))
        rig.expectLatest(on: rig.a.config, "the later uploads")
        expectProbe(!rig.p.has(list.y, on: rig.a), "\(rig.what): 0.7.8's later removal is taken (\(rig.p.report))")
        SyncDriveText.rounds([rig.p.b, rig.a], from: 90, count: 2)
        rig.expectLatest(on: rig.p.b.config, "on B")
        SyncDriveText.expectQuietAndEqual(list, [rig.a, rig.p.b], at: 100, rig.what)
    }

    private func stamp(of mac: ProbeMac, _ list: SyncedListKey) -> AIConfig.JSONValue? {
        guard case let .object(entries)? = (try? SyncedPair.object(at: mac.engine.stateURL))?["entries"],
              case let .object(entry)? = entries[list.key], let modified = entry["modified"], let by = entry["by"] else { return nil }
        return .object(["modified": modified, "by": by])
    }

    @Test(arguments: SyncCases.some(based, 3))
    private func aRemovalOn078OnTopOfAnEntryFrom078IsTakenByAMacUpdatedMeanwhile(_ list: SyncedListKey) throws {
        let rig = try ComebackRig(list, "0.7.8 removes on top of A's last 0.7.8 upload")
        try rig.upload(at: 10) { list.add(&$0, list.x) }
        let old = OlderMac(list, drive: rig.p.drive)
        try old.sync(at: pt(11))
        old.edit(at: pt(20)) { rig.last(&$0); list.remove(&$0, list.gone); list.add(&$0, list.own) }
        try #require(try old.sync(at: pt(20.2)).contains(list.key), "setup \(rig.what): 0.7.8's change is up")
        rig.a.sync(at: pt(21))
        rig.expectLatest(on: rig.a.config, adding: [list.own], "after 0.7.8's change")
    }

    @Test(arguments: SyncCases.some(based, [false, true]))
    private func aRemovalUploadedOn078ReachesAMacThatReadsOnlyTheNextUploadOfThisVersion(_ list: SyncedListKey, _ comesBack: Bool) throws {
        let rig = try ComebackRig(list, "removed on 0.7.8, \(comesBack ? "the upload before came back" : "then A updated and changed something")")
        let stale = try rig.upload(at: 10) { rig.first(&$0); list.add(&$0, list.own) }
        try rig.upload(at: 20) { rig.last(&$0); list.remove(&$0, list.gone); list.add(&$0, list.x) }
        if comesBack {
            try stale.write(to: rig.p.settingsURL)
            rig.a.sync(at: pt(30))
        } else {
            try rig.upload(at: 30, on078: false) { list.add(&$0, list.y) }
        }
        SyncDriveText.rounds([rig.p.b, rig.a], from: 40, count: 2)
        for mac in [rig.a, rig.p.b] { rig.expectLatest(on: mac.config, "on \(mac.name)") }
    }
    @Test(arguments: SyncCases.some(based, 2))
    private func anItemAddedBeforeAnotherMacsMergeStaysWhenAnUploadFromBeforeItComesBack(_ list: SyncedListKey) throws {
        let rig = try ComebackRig(list, "A's first 0.7.8 upload came back after B's merge"), b = rig.p.b
        let stale = try rig.upload(at: 10) { list.add(&$0, list.own) }
        try rig.upload(at: 15) { list.add(&$0, list.x) }
        b.sync(at: pt(16))
        try rig.upload(by: b, at: 17) { list.add(&$0, list.y) }
        rig.a.sync(at: pt(18))
        try rig.upload(at: 20) { list.remove(&$0, list.gone) }
        try rig.upload(by: b, at: 25, on078: false) { list.remove(&$0, list.own) }
        rig.a.sync(at: pt(27))
        try #require(rig.p.both(list.x) && rig.p.both(list.y), "setup \(rig.what): \(rig.p.report)")
        try stale.write(to: rig.p.settingsURL)
        SyncDriveText.rounds([rig.a, b], from: 30, count: 2)
        expectProbe([list.x, list.y, list.start[2]].allSatisfy(rig.p.both), "\(rig.what): nothing lost (\(rig.p.report))")
    }

    @Test(arguments: SyncCases.some(based, 2))
    private func anItemAddedAgainStaysWhenTwo078UploadsAndThenItsRemovalComeBack(_ list: SyncedListKey) throws {
        let rig = try ComebackRig(list, "two 0.7.8 uploads, then the removal came back"), b = rig.p.b, first = try rig.file
        let older = try rig.upload(at: 15) { list.add(&$0, list.x) }
        b.sync(at: pt(16))
        b.edit(at: pt(26)) { list.remove(&$0, list.gone) }
        try #require(b.sync(at: pt(26.2)).uploaded.contains(list.key), "setup \(rig.what): the removal is up")
        let removal = try rig.file
        try first.write(to: rig.p.settingsURL)
        b.sync(at: pt(28))
        b.edit(at: pt(32)) { list.add(&$0, list.gone) }
        try #require(b.sync(at: pt(32.2)).uploaded.contains(list.key), "setup \(rig.what): the addition is up")
        for (index, file) in [older, removal].enumerated() {
            try file.write(to: rig.p.settingsURL)
            b.sync(at: pt(33 + Double(index)))
            expectProbe(rig.p.has(list.gone, on: b), "\(rig.what), upload \(index + 1) back: \(list.gone) stays on B (\(rig.p.report))")
        }
    }
}
