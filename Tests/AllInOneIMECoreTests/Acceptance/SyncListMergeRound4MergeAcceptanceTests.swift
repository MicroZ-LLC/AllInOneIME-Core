import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum OfflineRun: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case iCloudDriveUnavailable
    case settingsNotDownloaded

    var testDescription: String { rawValue }
}

extension SyncedPair {
    func offlineRun(_ mac: ProbeMac, at: Date, _ how: OfflineRun) throws {
        switch how {
        case .settingsNotDownloaded:
            try waitingRun(mac, at: at)
        case .iCloudDriveUnavailable:
            mac.use(drive: world.path("\(mac.name)-no-drive"))
            let report = mac.sync(at: at)
            mac.use(drive: drive)
            try #require(report.outcome == .unavailable, "setup: the run without iCloud Drive says \(report.outcome)")
        }
    }

    var remote: ICloudSync.RemoteSettings? {
        (try? Data(contentsOf: drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)")))
            .flatMap { try? ICloudSync.RemoteSettings.parse($0) }
    }

    func iCloudFallsBackToAnOlderCopy(afterBDeletes name: String) throws {
        let lagging = world.path("\(drive.lastPathComponent)-A-lagging"), met = world.path("\(drive.lastPathComponent)-met")
        probeCopyDrive(drive, lagging)
        b.edit(at: pt(10)) { $0.customCommands.removeAll { $0.name == name } }
        b.sync(at: pt(10))
        a.use(drive: lagging)
        a.edit(at: pt(11)) { $0.maxTokens = 3000 }
        a.sync(at: pt(11))
        probeCollide(server: lagging, other: drive, into: met)
        probeCopyDrive(met, drive)
        a.use(drive: drive)
        let theirs = try #require(remote?.entries[ICloudSync.commandsKey], "setup: iCloud has the custom commands")
        let record = try #require(b.state.entries[ICloudSync.commandsKey], "setup: B has a record of them")
        let names = theirs.value.flatMap { ICloudSync.decodes([CustomCommand].self, $0) }?.map(\.name) ?? []
        try #require(names.contains(name) && theirs.stamp < record.stamp,
                     "setup: iCloud's commands (\(names), \(theirs.stamp)) are older than B's record (\(record.stamp))")
    }
}

@Suite(.serialized)
struct SyncListMergeRound4MergeAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests

    @Test func aDeletionThisMacSyncedStaysDeletedWhenICloudFallsBackToAnOlderCopy() throws {
        let p = SyncedPair(.commands, "r4-older")
        try #require(p.ready, "setup: \(p.report)")
        try p.iCloudFallsBackToAnOlderCopy(afterBDeletes: "beta")
        p.b.edit(at: pt(12)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.sync(at: pt(13))
        expectProbe(!p.has("beta", on: p.b), "after B's run: beta, deleted on B and synced, isn't back on B (\(p.report))")
        p.settle(from: 14)
        expectProbe(p.neither("beta"), "after more runs: beta stays deleted on both Macs (\(p.report))")
        expectProbe(p.both("delta"), "after more runs: B's delta on both Macs (\(p.report))")
        expectProbe(p.both("alpha") && p.both("gamma"), "nothing else lost (\(p.report))")
    }

    @Test func withNoChangeSinceAnOlderCopyOfICloudsListGetsThisMacsBack() throws {
        let p = SyncedPair(.commands, "r4-olderAlone")
        try #require(p.ready, "setup: \(p.report)")
        try p.iCloudFallsBackToAnOlderCopy(afterBDeletes: "beta")
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(p.neither("beta"), "beta stays deleted on both Macs (\(p.report))")
    }

    static func twoEdits(of item: EditableItem) -> (a: String, b: String) {
        item.list.key == ICloudSync.commandsKey ? ("first edit on A", "edited on B") : (item.theirs, item.saved)
    }

    @Test(arguments: EditableItem.all, [true, false])
    func anItemPutBackToItsEarlierVersionLastWinsOverAnOlderEdit(_ item: EditableItem, _ alone: Bool) throws {
        let p = SyncedPair(item.list, "r4-putBack-\(alone)")
        let common = try #require(item.read(p.a.config, item.name), "setup: \(p.report)")
        try #require(p.ready && item.read(p.b.config, item.name) == common, "setup: \(p.report)")
        let edits = Self.twoEdits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, edits.a) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, edits.b) }
        p.a.edit(at: pt(12)) { config in
            item.set(&config, item.name, common)
            if !alone { item.list.add(&config, item.list.x) }
        }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(item.list.key), \(alone ? "put back alone" : "put back with \(item.list.x) added")"
        expectProbe(item.read(p.a.config, item.name) == common && item.read(p.b.config, item.name) == common,
                    "\(who): A's version at 12 (\(common)) over B's edit at 11 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        if !alone { expectProbe(p.both(item.list.x), "\(who): A's \(item.list.x) kept (\(p.report))") }
    }

    @Test(arguments: EditableItem.all)
    func anItemPutBackBeforeANewerEditTakesTheNewerEdit(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r4-putBackOlder")
        let common = try #require(item.read(p.a.config, item.name), "setup: \(p.report)")
        let edits = Self.twoEdits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, edits.a) }
        p.a.sync(at: pt(10))
        p.a.edit(at: pt(11)) { item.set(&$0, item.name, common) }
        p.a.sync(at: pt(11))
        p.b.edit(at: pt(12)) { item.set(&$0, item.name, edits.b) }
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == edits.b && item.read(p.b.config, item.name) == edits.b,
                    "\(item.list.key): B's edit at 12 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
    }

    @Test(arguments: EditableItem.all, OfflineRun.allCases)
    func anEditMadeOfflineStaysOlderThanANewerOneAfterAnUnrelatedSave(_ item: EditableItem, _ offline: OfflineRun) throws {
        let p = SyncedPair(item.list, "r4-unrelated-\(offline)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, older) }
        try p.offlineRun(p.a, at: pt(10.5), offline)
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, newer) }
        p.b.sync(at: pt(11))
        p.a.edit(at: pt(12)) { $0.maxTokens = 3000 }
        try p.offlineRun(p.a, at: pt(12.5), offline)
        p.a.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(item.list.key), A's runs \(offline)"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): B's edit at 11 over A's at 10 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.a.config.maxTokens == 3000 && p.b.config.maxTokens == 3000,
                    "\(who): A's unrelated setting on both Macs (A \(p.a.config.maxTokens), B \(p.b.config.maxTokens))")
    }

    @Test(arguments: EditableItem.all, OfflineRun.allCases)
    func anEditMadeOfflineAfterTheOtherMacsStillWins(_ item: EditableItem, _ offline: OfflineRun) throws {
        let p = SyncedPair(item.list, "r4-unrelatedNewer-\(offline)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, older) }
        p.b.sync(at: pt(11))
        p.a.edit(at: pt(11.5)) { item.set(&$0, item.name, newer) }
        try p.offlineRun(p.a, at: pt(11.75), offline)
        p.a.edit(at: pt(12)) { $0.maxTokens = 3000 }
        p.a.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key), \(offline): A's edit at 11.5 over B's at 11 (\(Times.versions(of: item, p.a, p.b)))")
    }
}
