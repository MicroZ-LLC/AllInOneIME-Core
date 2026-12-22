import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private let minutesPerDay = 1440.0

@Suite
struct SyncRemovalLifetimeAcceptanceTests {
    static func listValue(_ list: SyncedListKey, holding item: String) throws -> AIConfig.JSONValue {
        let values = ICloudSync.values(of: list.config(with: [item]), in: Set(ICloudSync.Category.allCases))
        guard case let .array(items)? = values[list.key], let last = items.last else { throw CocoaError(.fileReadCorruptFile) }
        return last
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, [false, true]))
    func anOlderVersionsEntryOverANewerOneLosesNothingAndTheUploadsStop(_ list: SyncedListKey, _ olderAlsoAdds: Bool) throws {
        let p = SyncedPair(list, "life-older")
        try #require(p.ready, "setup: \(p.report)")
        let entry = try #require(SyncDriveText.entry(list.key, in: p.drive))
        guard case let .array(before)? = entry["value"] else { throw CocoaError(.fileReadCorruptFile) }
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10.5))
        p.b.sync(at: pt(11))
        p.b.edit(at: pt(12)) { list.remove(&$0, list.gone) }
        p.b.sync(at: pt(12.5))
        p.a.sync(at: pt(13))
        try #require(p.both(list.x) && p.neither(list.gone), "setup: \(p.report)")
        let held = Set(p.items(p.a))
        var value = before
        if olderAlsoAdds { value.append(try Self.listValue(list, holding: list.y)) }
        var file = try SyncedPair.object(at: p.settingsURL)
        file[list.key] = .object(["value": .array(value), "modified": .string(ICloudSync.dateText(pt(20))),
                                  "by": .string("mac-on-0.7.8")])
        try SyncedPair.write(file, to: p.settingsURL)
        p.settle(from: 21)
        let want = held.union(olderAlsoAdds ? [list.y] : [])
        for mac in [p.a, p.b] {
            expectProbe(want.isSubset(of: Set(p.items(mac))), "\(list.key): nothing lost on \(mac.name), want \(want.sorted()) (\(p.report))")
        }
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: 40, "\(list.key) after 0.7.8")
    }

    @Test(arguments: [false, true])
    func anEditAndARemovalAfterTheUpgradeFrom078StandOverALaterStaleUpload(_ bChanges: Bool) throws {
        let p = SyncedPair(.commands, "life-upgrade")
        try #require(p.ready, "setup: \(p.report)")
        try p.asThePreviousVersionLeftThem()
        p.b.edit(at: pt(15)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.sync(at: pt(15.5))
        p.a.sync(at: pt(16))
        try #require(p.both("delta"), "setup: \(p.report)")
        let view = p.world.root.appendingPathComponent("view")
        probeCopyDrive(p.drive, view)
        let (changer, stale) = bChanges ? (p.b, p.a) : (p.a, p.b)
        changer.edit(at: pt(20), SyncListMergeItemAcceptanceTests.edit("alpha", "edited after the upgrade"))
        changer.sync(at: pt(20.5))
        changer.edit(at: pt(21)) { $0.customCommands.removeAll { $0.name == "beta" } }
        changer.sync(at: pt(21.5))
        probeCopyDrive(view, p.drive)
        stale.edit(at: pt(25)) { $0.customCommands.append(probeCommand("echo")) }
        stale.sync(at: pt(25.5))
        p.settle(from: 26)
        for mac in [p.a, p.b] {
            let alpha = SyncListMergeItemAcceptanceTests.prompt("alpha", mac)
            expectProbe(alpha == "edited after the upgrade", "the edit stands on \(mac.name) (\(alpha ?? "no alpha"))")
        }
        expectProbe(p.neither("beta"), "the removal stands (\(p.report))")
        expectProbe(["gamma", "delta", "echo"].allSatisfy(p.both), "the additions and the rest kept (\(p.report))")
        SyncDriveText.expectQuietAndEqual(.commands, [p.a, p.b], at: 40, "after the upgrade")
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, 3))
    func aRecordOlderThan180DaysIsDroppedAtTheNextChangeAndCausesNoUploadByItself(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "life-expiry")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10.5))
        p.b.sync(at: pt(11))
        p.a.sync(at: pt(12))
        expectProbe(SyncDriveText.removals(list.key, in: p.drive)?.count == 1, "\(list.key): recorded")
        let young = 10 + 179 * minutesPerDay
        p.a.edit(at: pt(young)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(young + 0.5))
        p.b.sync(at: pt(young + 1))
        expectProbe(SyncDriveText.removals(list.key, in: p.drive)?.count == 1, "\(list.key): a record 179 days old is kept")
        let old = 10 + 181 * minutesPerDay
        let text = try Data(contentsOf: p.settingsURL)
        let uploads = [p.a.sync(at: pt(old)), p.b.sync(at: pt(old + 1))].map(\.uploaded)
        expectProbe(uploads.allSatisfy(\.isEmpty), "\(list.key): nothing uploaded just because a record expired (\(uploads))")
        expectProbe(try Data(contentsOf: p.settingsURL) == text, "\(list.key): settings.json untouched")
        p.a.edit(at: pt(old + 2)) { list.add(&$0, list.y) }
        p.a.sync(at: pt(old + 2.5))
        let records = SyncDriveText.removals(list.key, in: p.drive)
        expectProbe(records == [:], "\(list.key): the old record is dropped (\(String(describing: records)))")
        p.settle(from: old + 3)
        expectProbe(p.neither(list.gone), "\(list.key): Macs that had taken the removal keep it (\(p.report))")
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: old + 20, "\(list.key) expiry")
    }

    private static func many(_ count: Int) -> [String] {
        let letters: [Character] = Array("abcdefghijklmnopqrstuvwxyz")
        return (0..<count).map { (index: Int) -> String in
            String(["Z", "q", letters[index / 676], letters[index / 26 % 26], letters[index % 26]])
        }
    }

    @Test func atMost5000RemovalRecordsAreKeptAndTheyAreTheNewest() throws {
        let list = SyncedListKey.hiddenWords, extra = Self.many(5100)
        let w = ProbeWorld()
        let drive = w.drive("life-cap")
        let a = ProbeMac("cap-A", in: w, drive: drive) { config in
            list.prepare(&config)
            config.redaction.customWords = list.start + extra
        }
        a.sync(at: pt(1))
        try #require(list.items(a.config).count == 5103, "setup: \(list.items(a.config).count) items")
        for (batch, range) in [0..<4900, 4900..<5100].enumerated() {
            let gone = Set(extra[range])
            a.edit(at: pt(Double(10 + batch))) { $0.redaction.customWords.removeAll(where: gone.contains) }
            a.sync(at: pt(Double(10 + batch) + 0.5))
            let count = SyncDriveText.removals(list.key, in: drive)?.count
            expectProbe(count == min(range.upperBound, 5000), "after \(range.upperBound) removals, \(count ?? -1) records")
        }
        let dates = SyncDriveText.removalDates(list.key, in: drive)
        let perBatch = (0..<2).map { batch in dates.filter { abs($0.timeIntervalSince(pt(Double(10 + batch)))) < 1 }.count }
        expectProbe(perBatch == [4800, 200], "the newest 5000 are kept (\(perBatch))")
        let quiet = a.sync(at: pt(20))
        expectProbe(quiet.uploaded.isEmpty, "quiet (\(quiet.uploaded))")
    }

    @Test(arguments: SyncCases.some([SyncedListKey.removedCandidates, .hiddenWords], [false, true]))
    func removing700ItemsAtOnceBringsNoneOfThemBack(_ list: SyncedListKey, _ otherWasAwayAndAdds: Bool) throws {
        let p = SyncedPair(list, "life-700"), extra = Self.many(700), gone = Set(extra)
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(7)) { config in
            if list.key == ICloudSync.hiddenWordsKey { config.redaction.customWords += extra } else { config.removedCandidates += extra }
        }
        SyncDriveText.rounds([p.a, p.b], from: 8, count: 1)
        try #require(p.items(p.b).count == list.start.count + 700, "setup: \(p.items(p.b).count) on B")
        p.a.edit(at: pt(11)) { config in
            if list.key == ICloudSync.hiddenWordsKey { config.redaction.customWords.removeAll(where: gone.contains) }
            else { config.removedCandidates.removeAll(where: gone.contains) }
        }
        if otherWasAwayAndAdds { p.b.edit(at: pt(10)) { list.add(&$0, list.y) } }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.a.sync(at: pt(14))
        let want = Set(list.start + (otherWasAwayAndAdds ? [list.y] : []))
        for mac in [p.a, p.b] {
            let held = Set(p.items(mac))
            expectProbe(held == want, "\(list.key), \(mac.name): \(held.intersection(gone).count) of 700 back, the rest \(held.subtracting(gone).sorted())")
        }
        p.b.sync(at: pt(15))
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: 20, "\(list.key), 700 removed")
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, 3))
    func aMacAwayLongerThan180DaysBringsItsRemovedItemBack(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "life-away")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10.5))
        let back = 10 + 200 * minutesPerDay
        p.a.edit(at: pt(back - 10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(back - 9))
        p.b.sync(at: pt(back))
        p.settle(from: back + 1)
        expectProbe(p.both(list.gone), "\(list.key): \(list.gone) is back, its record had expired (\(p.report))")
        expectProbe(p.both(list.x), "\(list.key): \(list.x) on both (\(p.report))")
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: back + 20, "\(list.key) long away")
    }

    @Test(arguments: SyncCases.some(SyncedListKey.all, [179.0, 181], [(false, false), (false, true), (true, false), (true, true)]))
    func aRemovalCountsFor180DaysAlsoWhenNobodyChangedTheListSince(
        _ given: (SyncedListKey, daysAway: Double, (bFirst: Bool, bAdds: Bool))
    ) throws {
        let (list, daysAway, (bFirst, bAdds)) = given
        let p = SyncedPair(list, "life-unchanged")
        try #require(p.ready, "setup: \(p.report)")
        let others = Set(p.items(p.b)).subtracting([list.gone]).union(bAdds ? [list.y] : [])
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(10.5))
        let back = 10 + daysAway * minutesPerDay
        if bAdds { p.b.edit(at: pt(back - 1)) { list.add(&$0, list.y) } }
        SyncDriveText.rounds(bFirst ? [p.b, p.a] : [p.a, p.b], from: back)
        let want = daysAway > 180 ? others.union([list.gone]) : others
        let what = "\(list.key), B back after \(Int(daysAway)) days\(bAdds ? " with an addition" : ""), \(bFirst ? "B" : "A") syncs first"
        for mac in [p.a, p.b] {
            expectProbe(Set(p.items(mac)) == want, "\(what): \(mac.name) holds \(want.sorted()) (\(p.report))")
        }
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: back + 20, what)
    }

    @Test func removingHiddenWordsFromICloudLeavesNoRemovalRecordOfThem() throws {
        let w = ProbeWorld()
        let drive = w.drive("life-remove")
        let prepare: (inout Config) -> Void = { $0.iCloudSync.hiddenWords = true }
        let a = ProbeMac("remove-A", in: w, drive: drive) { prepare(&$0); $0.redaction.customWords = ["Acme", "Bolt"] }
        let b = ProbeMac("remove-B", in: w, drive: drive, prepare)
        SyncDriveText.rounds([a, b], from: 1, count: 2)
        a.edit(at: pt(10)) { $0.redaction.customWords = ["Acme"] }
        a.sync(at: pt(10.5))
        b.sync(at: pt(11))
        let records = SyncDriveText.removals(ICloudSync.hiddenWordsKey, in: drive) ?? [:]
        expectProbe(records.count == 1, "setup: the removal is recorded (\(records))")
        for (index, mac) in [a, b].enumerated() {
            mac.edit(at: pt(12 + Double(index))) { $0.iCloudSync.hiddenWords = false }
            mac.sync(at: pt(12.5 + Double(index)))
        }
        try a.engine.removeFromICloud(.hiddenWords)
        SyncDriveText.rounds([a, b], from: 20, count: 2)
        let text = SyncDriveText.everyFile(under: drive)
        expectProbe(SyncDriveText.entry(ICloudSync.hiddenWordsKey, in: drive) == nil, "no hidden words entry")
        expectProbe(!text.contains(ICloudSync.hiddenWordsKey.lowercased()), "nothing about hidden words in the folder")
        expectProbe(records.keys.allSatisfy { !text.contains($0.lowercased()) }, "no removal record of a hidden word")
        expectProbe(!text.contains("acme") && !text.contains("bolt"), "no hidden word's text")
    }

    @Test(arguments: SyncCases.some([SyncedListKey.commands, .hiddenWords, .removedCandidates, .outputLanguages, .inputLanguages], [false, true]))
    func aReorderArrivesEvenWhenAStaleViewOverwroteItsUpload(_ list: SyncedListKey, _ otherAlsoAdds: Bool) throws {
        let p = SyncedPair(list, "life-reorder")
        try #require(p.ready, "setup: \(p.report)")
        let zero = p.world.root.appendingPathComponent("zero")
        probeCopyDrive(p.drive, zero)
        let reordered = Array(p.items(p.a).reversed())
        p.a.edit(at: pt(10)) { config in
            if list.key == ICloudSync.commandsKey {
                config.customCommands.reverse()
            } else if list.key == ICloudSync.hiddenWordsKey {
                config.redaction.customWords.reverse()
            } else if list.key == ICloudSync.removedCandidatesKey {
                config.removedCandidates.reverse()
            } else if list.key == "outputLanguages" {
                config.setOrder(Array(config.outputLanguages.reversed()))
            } else {
                config.setOrder(Array(config.inputLanguages.reversed()))
            }
        }
        try #require(p.items(p.a) == reordered, "setup: reordered on A (\(p.items(p.a)))")
        p.a.sync(at: pt(10.5))
        probeCopyDrive(zero, p.drive)
        if otherAlsoAdds { p.b.edit(at: pt(11)) { list.add(&$0, list.y) } }
        p.b.sync(at: pt(11.5))
        p.settle(from: 12)
        for mac in [p.a, p.b] {
            let kept = p.items(mac).filter(reordered.contains)
            expectProbe(kept == reordered, "\(list.key): A's order \(reordered) on \(mac.name) (\(p.report))")
        }
        if otherAlsoAdds { expectProbe(p.both(list.y), "\(list.key): B's addition kept (\(p.report))") }
        SyncDriveText.expectQuietAndEqual(list, [p.a, p.b], at: 30, "\(list.key) reorder")
    }

    @Test(arguments: [false, true])
    func additionsOnAStaleViewPastTheOutputLanguageLimitEndEqualWithinIt(_ bSyncsFirst: Bool) throws {
        let p = SyncedPair(.outputLanguages, "life-over")
        try #require(p.ready, "setup: \(p.report)")
        let zero = p.world.root.appendingPathComponent("zero")
        probeCopyDrive(p.drive, zero)
        p.a.edit(at: pt(10)) { config in ["ja", "fr"].forEach { SyncedListKey.outputLanguages.add(&config, $0) } }
        p.b.edit(at: pt(11)) { config in ["de", "es"].forEach { SyncedListKey.outputLanguages.add(&config, $0) } }
        let (first, second) = bSyncsFirst ? (p.b, p.a) : (p.a, p.b)
        first.sync(at: pt(12))
        probeCopyDrive(zero, p.drive)
        second.sync(at: pt(13))
        SyncDriveText.rounds([first, second], from: 14, count: 5)
        for mac in [p.a, p.b] {
            expectProbe((1...AIConfig.maxOutputLanguages).contains(p.items(mac).count), "within the limits (\(p.report))")
        }
        SyncDriveText.expectQuietAndEqual(.outputLanguages, [p.a, p.b], at: 40, "over the limit")
    }

    @Test(arguments: [SyncedListKey.outputLanguages, .inputLanguages], [false, true])
    func removalsOnTwoMacsThatWouldEmptyALanguageListLeaveAtLeastOne(_ list: SyncedListKey, _ overwriting: Bool) throws {
        let w = ProbeWorld()
        let drive = w.drive("life-empty")
        let prepare: @Sendable (inout Config) -> Void = { config in
            config.setOrder([OutputLanguage.english])
            config.setOrder([Language.english])
        }
        let a = ProbeMac("empty-A", in: w, drive: drive) { config in
            prepare(&config)
            list.add(&config, "zh")
        }
        let b = ProbeMac("empty-B", in: w, drive: drive, prepare)
        SyncDriveText.rounds([a, b], from: 1, count: 2)
        try #require(list.items(a.config) == ["en", "zh"] && list.items(b.config) == ["en", "zh"], "setup")
        let zero = w.root.appendingPathComponent("zero")
        probeCopyDrive(drive, zero)
        a.edit(at: pt(10)) { config in
            list.remove(&config, "en")
            config.outputLanguage = config.outputLanguages[0]
            config.defaultInput = config.inputLanguages[0]
        }
        b.edit(at: pt(11)) { list.remove(&$0, "zh") }
        a.sync(at: pt(12))
        if overwriting { probeCopyDrive(zero, drive) }
        b.sync(at: pt(13))
        SyncDriveText.rounds([a, b], from: 14, count: 5)
        for mac in [a, b] {
            expectProbe(!list.items(mac.config).isEmpty, "\(list.key): \(mac.name) keeps one (\(list.items(mac.config)))")
        }
        SyncDriveText.expectQuietAndEqual(list, [a, b], at: 40, "\(list.key) emptied")
    }
}
