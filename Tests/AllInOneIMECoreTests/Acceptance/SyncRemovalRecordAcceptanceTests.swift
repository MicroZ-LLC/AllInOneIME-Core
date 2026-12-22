import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum SyncDriveText {
    static func settingsURL(_ drive: URL) -> URL {
        drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)")
    }

    static func entry(_ key: String, in drive: URL) -> [String: AIConfig.JSONValue]? {
        guard case let .object(fields)? = (try? SyncedPair.object(at: settingsURL(drive)))?[key] else { return nil }
        return fields
    }

    static func removals(_ key: String, in drive: URL) -> [String: String]? {
        guard case let .object(records)? = entry(key, in: drive)?["removals"] else { return nil }
        return records.compactMapValues { if case let .string(text) = $0 { text } else { nil } }
    }

    static func removalDates(_ key: String, in drive: URL) -> [Date] {
        (removals(key, in: drive) ?? [:]).values.compactMap(ICloudSync.date).sorted()
    }

    static func everyFile(under folder: URL) -> String {
        let paths = (try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? []
        return paths.compactMap { try? String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }.joined().lowercased()
    }

    static func state(_ mac: ProbeMac) -> String {
        ((try? String(contentsOf: mac.engine.stateURL, encoding: .utf8)) ?? "").lowercased()
    }

    static func rounds(_ macs: [ProbeMac], from minute: Double, count: Int = 4) {
        var at = minute
        for _ in 0..<count {
            for mac in macs {
                mac.sync(at: pt(at))
                at += 1
            }
        }
    }

    static func expectQuietAndEqual(_ list: SyncedListKey, _ macs: [ProbeMac], at minute: Double, _ what: String) {
        let lists = macs.map { list.items($0.config) }
        expectProbe(lists.allSatisfy { $0 == lists[0] }, "\(what): the same list in the same order on every Mac (\(lists))")
        let uploads = macs.enumerated().map { $0.element.sync(at: pt(minute + Double($0.offset))).uploaded }
        expectProbe(uploads.allSatisfy(\.isEmpty), "\(what): one more run of each uploads nothing (\(uploads))")
    }
}

struct OverlapOrder: Sendable, CustomTestStringConvertible {
    let macs: [Int]
    let overwriting: Bool

    var testDescription: String { macs.map { ["A", "B", "C"][$0] }.joined() + (overwriting ? " overwriting" : " in turn") }

    static let all: [OverlapOrder] = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]].flatMap { order in
        [false, true].map { OverlapOrder(macs: order, overwriting: $0) }
    }
}

@Suite
struct SyncRemovalRecordAcceptanceTests {
    @Test(arguments: SyncedListKey.all)
    func aListEntryHasAnEmptyRemovalsFieldBeforeAnythingIsRemoved(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rec-empty")
        try #require(p.ready, "setup: \(p.report)")
        let records = SyncDriveText.removals(list.key, in: p.drive)
        expectProbe(records == [:], "\(list.key): removals present and empty (\(String(describing: records)))")
    }

    @Test(arguments: SyncedListKey.all)
    func aRemovalIsRecordedUnderAHashWithItsDateAndAddingItAgainClearsIt(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rec-clear")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10.5))
        let records = SyncDriveText.removals(list.key, in: p.drive) ?? [:]
        expectProbe(records.count == 1, "\(list.key): one removal record (\(records))")
        expectProbe(records.keys.allSatisfy { $0.lowercased() != list.gone.lowercased() && $0.count >= 16 },
                    "\(list.key): the record's key is a hash, not the item (\(records))")
        let dates = SyncDriveText.removalDates(list.key, in: p.drive)
        expectProbe(dates.first.map { abs($0.timeIntervalSince(pt(10))) < 1 } ?? false, "\(list.key): dated when removed (\(records))")
        p.b.sync(at: pt(11))
        expectProbe(!p.has(list.gone, on: p.b), "\(list.key): B took the removal (\(p.report))")
        p.b.edit(at: pt(12)) { list.add(&$0, list.gone) }
        p.b.sync(at: pt(12.5))
        p.settle(from: 13)
        expectProbe(p.both(list.gone), "\(list.key): added again, on both Macs (\(p.report))")
        let after = SyncDriveText.removals(list.key, in: p.drive)
        expectProbe(after == [:], "\(list.key): its record is cleared (\(String(describing: after)))")
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: 30, "\(list.key) added again")
    }

    @Test(arguments: [false, true])
    func aRemovedHiddenWordsTextIsNowhereInICloudNorInAnyStateFile(_ removedWhileOffline: Bool) throws {
        let secret = "Xylophqor"
        let w = ProbeWorld()
        let drive = w.drive("rec-private")
        let prepare: (inout Config) -> Void = { $0.iCloudSync.hiddenWords = true }
        let a = ProbeMac("private-A", in: w, drive: drive) { prepare(&$0); $0.redaction.customWords = ["Acme", secret] }
        let b = ProbeMac("private-B", in: w, drive: drive, prepare), c = ProbeMac("private-C", in: w, drive: drive, prepare)
        SyncDriveText.rounds([a, b, c], from: 1, count: 2)
        a.edit(at: pt(10)) { $0.redaction.customWords.append("Bolt") }
        a.sync(at: pt(10.5))
        SyncDriveText.rounds([b, c, a], from: 11, count: 2)
        try #require([a, b, c].allSatisfy { $0.hidden.contains(secret) }, "setup: all three hold the word")
        try #require(SyncDriveText.everyFile(under: drive).contains(secret.lowercased()), "setup: it went to iCloud")
        if removedWhileOffline { b.use(drive: w.root.appendingPathComponent("nowhere/drive")) }
        b.edit(at: pt(20)) { $0.redaction.customWords.removeAll { $0 == secret } }
        b.sync(at: pt(20.5))
        b.use(drive: drive)
        SyncDriveText.rounds([b, a, c], from: 21)
        expectProbe([a, b, c].allSatisfy { !$0.hidden.contains(secret) }, "removed on all (\(a.hidden), \(b.hidden), \(c.hidden))")
        expectProbe(!SyncDriveText.everyFile(under: drive).contains(secret.lowercased()), "its text is nowhere in iCloud")
        for mac in [a, b, c] {
            expectProbe(!SyncDriveText.state(mac).contains(secret.lowercased()), "its text is not in \(mac.name)'s state.json")
        }
        let records = SyncDriveText.removals(ICloudSync.hiddenWordsKey, in: drive)
        expectProbe(records?.count == 1, "the removal is recorded (\(String(describing: records)))")
    }

    @Test(arguments: SyncCases.some(
        [SyncedListKey.commands, .hiddenWords, .englishWords, .removedCandidates, .fuzzyPinyin, .outputLanguages], OverlapOrder.all))
    func threeChangesEndTheSameWhateverOrderTheMacsSyncIn(_ list: SyncedListKey, _ order: OverlapOrder) throws {
        let p = SyncedPair(list, "rec-orders")
        try #require(p.ready, "setup: \(p.report)")
        let c = p.third("rec-orders-C")
        let macs = [p.a, p.b, c]
        SyncDriveText.rounds(macs, from: 7, count: 1)
        try #require(list.start.allSatisfy { list.items(c.config).contains($0) }, "setup: C holds the start list")
        let zero = p.world.root.appendingPathComponent("zero")
        probeCopyDrive(p.drive, zero)
        let third = ThreeMacKey.all.first { $0.list.key == list.key }!.third
        p.a.edit(at: pt(12)) { list.remove(&$0, list.gone) }
        p.b.edit(at: pt(11)) { list.add(&$0, list.y) }
        c.edit(at: pt(13)) { list.add(&$0, third) }
        var at = 20.0
        for index in order.macs {
            if order.overwriting { probeCopyDrive(zero, p.drive) }
            macs[index].sync(at: pt(at))
            at += 1
        }
        SyncDriveText.rounds(order.macs.map { macs[$0] }, from: 30)
        let want = Set(list.start).subtracting([list.gone]).union([list.y, third])
        for mac in macs {
            expectProbe(Set(list.items(mac.config)) == want,
                        "\(list.key), \(order.testDescription): \(mac.name) holds \(list.items(mac.config)), want \(want.sorted())")
        }
        SyncDriveText.expectQuietAndEqual(list, macs, at: 60, "\(list.key), \(order.testDescription)")
    }

    @Test(arguments: SyncCases.some(OverlapOrder.all.filter { $0.macs.last == 2 }, [true, false]))
    func anEditAndARemovalOfOneCommandGoByTheLaterOne(_ order: OverlapOrder, _ editIsLater: Bool) throws {
        let p = SyncedPair(.commands, "rec-edit-remove")
        try #require(p.ready, "setup: \(p.report)")
        let macs = [p.a, p.b]
        let zero = p.world.root.appendingPathComponent("zero")
        probeCopyDrive(p.drive, zero)
        p.a.edit(at: pt(10)) { $0.customCommands.removeAll { $0.name == "alpha" } }
        p.b.edit(at: pt(editIsLater ? 11 : 9), SyncListMergeItemAcceptanceTests.edit("alpha", "edited on B"))
        var at = 20.0
        for index in order.macs.filter({ $0 < 2 }) {
            if order.overwriting { probeCopyDrive(zero, p.drive) }
            macs[index].sync(at: pt(at))
            at += 1
        }
        SyncDriveText.rounds(macs, from: 30)
        let want: String? = editIsLater ? "edited on B" : nil
        for mac in macs {
            let held = SyncListMergeItemAcceptanceTests.prompt("alpha", mac)
            expectProbe(held == want, "\(order.testDescription), edit later \(editIsLater): \(mac.name) holds \(held ?? "no alpha")")
        }
        SyncDriveText.expectQuietAndEqual(.commands, macs, at: 60, "edit and removal")
    }

    private func expectTheChangeGoesUp(_ list: SyncedListKey, over broken: [String: AIConfig.JSONValue], _ p: SyncedPair,
                                       _ what: String) throws {
        var file = try SyncedPair.object(at: p.settingsURL)
        var entry = broken
        entry["modified"] = .string(ICloudSync.dateText(pt(8)))
        entry["by"] = .string("another-mac")
        file[list.key] = .object(entry)
        try SyncedPair.write(file, to: p.settingsURL)
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        let run = p.a.sync(at: pt(10.5))
        expectProbe(run.uploaded.contains(list.key), "\(what): A's newer change went up (\(run.uploaded))")
        let value = String(describing: SyncDriveText.entry(list.key, in: p.drive)?["value"])
        expectProbe(value.contains(list.x), "\(what): iCloud holds \(list.x) (\(value))")
        p.settle(from: 11)
        expectProbe(p.both(list.x) && list.start.allSatisfy(p.both), "\(what): everything on both Macs (\(p.report))")
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: 30, what)
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, 3))
    func aDeletedListEntryInICloudDoesNotStopANewerChange(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rec-deleted")
        try #require(p.ready, "setup: \(p.report)")
        try expectTheChangeGoesUp(list, over: ["deleted": .bool(true)], p, "\(list.key) deleted in iCloud")
    }

    @Test func anUnseenICloudEntryWithTwoCommandsOfOneNameIsRefusedOnceAndTheNextChangeGoesUp() throws {
        let p = SyncedPair(.commands, "rec-twice")
        try #require(p.ready, "setup: \(p.report)")
        var file = try SyncedPair.object(at: p.settingsURL)
        var entry = try #require(SyncDriveText.entry(ICloudSync.commandsKey, in: p.drive))
        guard case let .array(commands)? = entry["value"], let first = commands.first else { throw CocoaError(.fileReadCorruptFile) }
        entry["value"] = .array(commands + [first])
        entry["modified"] = .string(ICloudSync.dateText(pt(8)))
        entry["by"] = .string("another-mac")
        file[ICloudSync.commandsKey] = .object(entry)
        try SyncedPair.write(file, to: p.settingsURL)
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        let refusing = p.a.sync(at: pt(10.5))
        expectProbe(refusing.refused[ICloudSync.commandsKey] != nil, "the invalid list is refused (\(refusing.refused))")
        expectProbe(!refusing.uploaded.contains(ICloudSync.commandsKey), "nothing is put over it in that run (\(refusing.uploaded))")
        expectProbe(p.has("delta", on: p.a) && p.items(p.a).count == 4, "A keeps its own list (\(p.report))")
        p.a.edit(at: pt(12)) { $0.customCommands.append(probeCommand("echo")) }
        let next = p.a.sync(at: pt(12.5))
        expectProbe(next.uploaded.contains(ICloudSync.commandsKey), "A's next change goes up (\(next.uploaded))")
        p.settle(from: 13)
        let want = SyncedListKey.commands.start + ["delta", "echo"]
        expectProbe(want.allSatisfy(p.both), "everything of A's on both Macs (\(p.report))")
        SyncDriveText.expectQuietAndEqual(.commands, [p.a, p.b], at: 30, "after the refused list")
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all.filter(\.mergedOnJoin), 3))
    func aJoiningMacsOwnItemsComeAfterICloudsOnes(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rec-join-order")
        try #require(p.ready, "setup: \(p.report)")
        let icloud = p.items(p.a)
        let c = p.third("rec-join-order-C") { config in
            list.add(&config, list.own)
            list.add(&config, list.x)
        }
        c.sync(at: pt(10))
        expectProbe(list.items(c.config) == icloud + [list.own, list.x], "\(list.key): \(list.items(c.config)), iCloud's \(icloud) first")
        SyncDriveText.rounds([p.a, p.b, c], from: 11)
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b, c], at: 40, "\(list.key) joined")
        expectProbe(p.items(p.a) == icloud + [list.own, list.x], "\(list.key): the same order on A (\(p.items(p.a)))")
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, 3))
    func aRemovalTimeLaterThanItsEntryCountsAsTheEntrysTime(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rec-future")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10.5))
        let records = SyncDriveText.removals(list.key, in: p.drive) ?? [:]
        try #require(records.count == 1, "\(list.key): A's removal is recorded (\(records))")
        var file = try SyncedPair.object(at: p.settingsURL)
        var entry = try #require(SyncDriveText.entry(list.key, in: p.drive))
        entry["removals"] = .object(records.mapValues { _ in .string(ICloudSync.dateText(pt(1_000_000))) })
        file[list.key] = .object(entry)
        try SyncedPair.write(file, to: p.settingsURL)
        p.b.sync(at: pt(12))
        expectProbe(!p.has(list.gone, on: p.b), "\(list.key): B took the removal (\(p.report))")
        p.b.edit(at: pt(20)) { list.add(&$0, list.gone) }
        p.b.sync(at: pt(20.5))
        p.settle(from: 21)
        expectProbe(p.both(list.gone), "\(list.key): the later addition wins over a removal dated in the future (\(p.report))")
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: 40, "\(list.key) future removal")
    }
}
