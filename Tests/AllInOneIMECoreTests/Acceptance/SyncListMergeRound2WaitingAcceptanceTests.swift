import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension ProbeWorld {
    func waitingView(_ name: String) throws -> URL {
        let url = root.appendingPathComponent("drives/" + name)
        let folder = url.appendingPathComponent(ICloudSync.folderName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("bplist00 placeholder".utf8).write(to: folder.appendingPathComponent(ICloudSyncFolder.placeholderName(of: ICloudSync.settingsFile)))
        return url
    }
}

extension SyncedPair {
    func roles(_ waiterIsA: Bool) -> (waiter: ProbeMac, other: ProbeMac) { waiterIsA ? (a, b) : (b, a) }

    func waitingRun(_ mac: ProbeMac, at: Date) throws {
        let view = try world.waitingView("\(mac.name)-waiting-\(at.timeIntervalSince1970)")
        mac.use(drive: view)
        let report = mac.sync(at: at)
        mac.use(drive: drive)
        try #require(report.outcome == .waiting, "setup: the run with a placeholder says \(report.outcome)")
    }

    func settle(_ first: ProbeMac, _ second: ProbeMac, from minute: Double) {
        for i in 0..<3 {
            first.sync(at: pt(minute + Double(2 * i)))
            second.sync(at: pt(minute + Double(2 * i) + 1))
        }
    }

    var settingsText: String {
        (try? String(contentsOf: drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)"), encoding: .utf8)) ?? "<none>"
    }
}

@Suite(.serialized)
struct SyncListMergeRound2WaitingAcceptanceTests {

    @Test(arguments: SyncedListKey.all, [true, false])
    func anAdditionMadeWhileSettingsWaitsIsMergedWhenTheFileArrives(_ list: SyncedListKey, _ waiterIsNewer: Bool) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(list, "wait1-\(waiterIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (w, o) = p.roles(waiterIsA)
            w.edit(at: pt(waiterIsNewer ? 13 : 11)) { list.add(&$0, list.x) }
            try p.waitingRun(w, at: pt(13.5))
            o.edit(at: pt(12)) { list.add(&$0, list.y) }
            o.sync(at: pt(12))
            w.sync(at: pt(14))
            p.settle(o, w, from: 15)
            let who = "\(list.key), \(w.name) waited, its edit the \(waiterIsNewer ? "newer" : "older")"
            expectProbe(p.both(list.x), "\(who): the waiting Mac's \(list.x) is kept on both Macs (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) is kept on both Macs (\(p.report))")
            expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        }
    }

    @Test(arguments: SyncedListKey.all, [true, false])
    func aRemovalMadeWhileSettingsWaitsIsMergedWhenTheFileArrives(_ list: SyncedListKey, _ waiterIsNewer: Bool) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(list, "wait-rm-\(waiterIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (w, o) = p.roles(waiterIsA)
            w.edit(at: pt(waiterIsNewer ? 13 : 11)) { list.remove(&$0, list.gone) }
            try p.waitingRun(w, at: pt(13.5))
            o.edit(at: pt(12)) { list.add(&$0, list.y) }
            o.sync(at: pt(12))
            w.sync(at: pt(14))
            p.settle(o, w, from: 15)
            let who = "\(list.key), \(w.name) waited, its removal the \(waiterIsNewer ? "newer" : "older")"
            expectProbe(p.neither(list.gone), "\(who): \(list.gone) removed while waiting stays removed (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) is kept on both Macs (\(p.report))")
        }
    }

    @Test(arguments: SyncedListKey.all)
    func editsMadeOverSeveralWaitingRunsAreMergedWhenTheFileArrives(_ list: SyncedListKey) throws {
        for waiterIsA in [true, false] {
            let p = SyncedPair(list, "wait3-\(waiterIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (w, o) = p.roles(waiterIsA)
            let last = list.start.last!
            w.edit(at: pt(11)) { list.add(&$0, list.x) }
            try p.waitingRun(w, at: pt(11.5))
            o.edit(at: pt(12)) { list.add(&$0, list.y) }
            o.sync(at: pt(12))
            w.edit(at: pt(13)) { list.remove(&$0, list.gone) }
            try p.waitingRun(w, at: pt(13.5))
            w.edit(at: pt(14)) { list.remove(&$0, last) }
            w.sync(at: pt(15))
            p.settle(o, w, from: 16)
            let who = "\(list.key), \(w.name) waited"
            expectProbe(p.both(list.x), "\(who): \(list.x), added in the first waiting run, is kept (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) is kept (\(p.report))")
            expectProbe(p.neither(list.gone), "\(who): \(list.gone), removed in the second waiting run, stays removed (\(p.report))")
            expectProbe(p.neither(last), "\(who): \(last), removed after the last waiting run, stays removed (\(p.report))")
        }
    }

    @Test(arguments: SyncedListKey.all)
    func whileTheFileNeverArrivesNothingIsLostHereAndNothingGoesUp(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "wait-never")
        try #require(p.ready, "setup: \(p.report)")
        let before = p.settingsText
        p.a.edit(at: pt(11)) { list.add(&$0, list.x) }
        let view = try p.world.waitingView("never")
        p.a.use(drive: view)
        for minute in [11.5, 12.5, 13.5] {
            let report = p.a.sync(at: pt(minute))
            expectProbe(report.outcome == .waiting && report.uploaded.isEmpty, "\(list.key): \(report.outcome), up \(report.uploaded)")
        }
        p.b.sync(at: pt(14))
        expectProbe(p.has(list.x, on: p.a), "\(list.key): the waiting Mac keeps its \(list.x) (\(p.report))")
        expectProbe(!p.has(list.x, on: p.b), "\(list.key): nothing went to the other Mac (\(p.report))")
        expectProbe(p.settingsText == before, "\(list.key): the shared settings.json is as it was")
        let names = (try FileManager.default.contentsOfDirectory(atPath: view.appendingPathComponent(ICloudSync.folderName).path)).sorted()
        expectProbe(names == [ICloudSyncFolder.placeholderName(of: ICloudSync.settingsFile)], "\(list.key): nothing written over the placeholder: \(names)")
    }

    @Test(arguments: SyncedListKey.all)
    func anEditMadeWhileWaitingGoesUpWhenTheFileArrives(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "wait-alone")
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(11)) { list.add(&$0, list.x); list.remove(&$0, list.gone) }
        try p.waitingRun(p.a, at: pt(11.5))
        p.a.sync(at: pt(12))
        p.settle(p.b, p.a, from: 13)
        expectProbe(p.both(list.x) && p.neither(list.gone), "\(list.key): \(p.report)")
        expectProbe(p.items(p.a) == p.items(p.b), "\(list.key): the same list on both (\(p.report))")
    }

    @Test(arguments: SyncedListKey.all)
    func withNoEditHereTheOtherMacsListArrivesAfterTheWait(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "wait-none")
        try #require(p.ready, "setup: \(p.report)")
        try p.waitingRun(p.a, at: pt(11))
        p.b.edit(at: pt(12)) { list.add(&$0, list.y); list.remove(&$0, list.gone) }
        p.b.sync(at: pt(12))
        p.a.sync(at: pt(13))
        expectProbe(p.both(list.y) && p.neither(list.gone), "\(list.key): \(p.report)")
        expectProbe(p.items(p.a) == p.items(p.b), "\(list.key): the same list on both (\(p.report))")
    }
}
